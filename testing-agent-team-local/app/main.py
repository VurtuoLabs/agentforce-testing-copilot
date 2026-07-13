"""FastAPI application – single-page UI + API for mission lifecycle."""

import json
import logging
from datetime import datetime, timezone
from pathlib import Path

from fastapi import FastAPI, Request, Depends, HTTPException
from fastapi.responses import HTMLResponse, StreamingResponse, JSONResponse
from fastapi.templating import Jinja2Templates
from rq import Queue
from sqlalchemy.orm import Session

from app.config import settings
from app.redis_client import redis_from_url
from app.database import get_db, init_db, SessionLocal
from app.models import Mission, MissionLog, OrgConnection, Iteration, TestResult, GeneratedCase
from salesforce.auth import router as auth_router
from worker.tasks import start_mission_job
from agents import visual_runner

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")

app = FastAPI(title="Agent Test Autopilot")
app.include_router(auth_router)

templates = Jinja2Templates(directory=str(Path(__file__).parent / "templates"))

redis_conn = redis_from_url(settings.redis_url)
task_queue = Queue(connection=redis_conn)


@app.on_event("startup")
def on_startup():
    init_db()


# ── Pages ──

@app.get("/", response_class=HTMLResponse)
def index(request: Request, org: str | None = None, db: Session = Depends(get_db)):
    org_conn = None
    missions = []
    if org:
        org_conn = db.query(OrgConnection).get(org)
        if org_conn:
            missions = (
                db.query(Mission)
                .filter_by(org_connection_id=org)
                .order_by(Mission.created_at.desc())
                .limit(20)
                .all()
            )
    return templates.TemplateResponse("index.html", {
        "request": request,
        "org": org_conn,
        "missions": missions,
        "agent_api_name": settings.agent_api_name,
        "max_iterations": settings.max_iterations,
        "visual_channel_url": settings.visual_channel_url,
        "visual_runner_ready": visual_runner.is_enabled(),
    })


# ── API ──

@app.post("/api/missions")
def create_mission(request: Request, db: Session = Depends(get_db)):
    params = dict(request.query_params)
    org_id = params.get("org_id", "")
    agent_name = params.get("agent_api_name", settings.agent_api_name)
    max_iter = int(params.get("max_iterations", settings.max_iterations))

    if not org_id:
        raise HTTPException(400, "org_id is required")
    if not agent_name:
        raise HTTPException(400, "agent_api_name is required")

    org = db.query(OrgConnection).get(org_id)
    if not org:
        raise HTTPException(404, "Org connection not found")

    dry_run = params.get("dry_run", "false").lower() in ("true", "1", "yes")
    execution_mode = (params.get("execution_mode") or "agent_api").strip().lower()
    if execution_mode not in ("agent_api", "visual"):
        raise HTTPException(400, "execution_mode must be agent_api or visual")
    visual_channel_url = (params.get("visual_channel_url") or "").strip()
    if execution_mode == "visual" and not visual_channel_url and not (settings.visual_channel_url or "").strip():
        raise HTTPException(
            400,
            "visual_channel_url is required for visual mode (or set VISUAL_CHANNEL_URL default)",
        )

    mission_config = {
        "agent_api_name": agent_name,
        "max_iterations": max_iter,
        "dry_run": dry_run,
        "execution_mode": execution_mode,
    }
    if visual_channel_url:
        mission_config["visual_channel_url"] = visual_channel_url
    vtimeout = params.get("visual_timeout_sec", "").strip()
    if vtimeout:
        try:
            mission_config["visual_timeout_sec"] = float(vtimeout)
        except ValueError:
            raise HTTPException(400, "visual_timeout_sec must be a number")

    mission = Mission(
        org_connection_id=org_id,
        agent_api_name=agent_name,
        max_iterations=max_iter,
        status="pending",
        config=mission_config,
    )
    db.add(mission)
    db.commit()
    db.refresh(mission)

    task_queue.enqueue(start_mission_job, mission.id, job_timeout="2h")

    return {"mission_id": mission.id, "status": "queued"}


@app.get("/api/missions/{mission_id}")
def get_mission(mission_id: str, db: Session = Depends(get_db)):
    mission = db.query(Mission).get(mission_id)
    if not mission:
        raise HTTPException(404, "Mission not found")

    iterations = db.query(Iteration).filter_by(mission_id=mission_id).order_by(Iteration.iteration_number).all()

    cfg = mission.config if isinstance(mission.config, dict) else {}
    return {
        "id": mission.id,
        "status": mission.status,
        "agent_api_name": mission.agent_api_name,
        "current_iteration": mission.current_iteration,
        "max_iterations": mission.max_iterations,
        "execution_mode": cfg.get("execution_mode", "agent_api"),
        "visual_channel_configured": bool(
            (cfg.get("visual_channel_url") or "").strip() or (settings.visual_channel_url or "").strip()
        ),
        "error_message": mission.error_message,
        "created_at": mission.created_at.isoformat() if mission.created_at else None,
        "iterations": [
            {
                "number": it.iteration_number,
                "phase": it.phase,
                "pass_rate": it.pass_rate,
                "passed": it.passed,
                "failed": it.failed,
                "total": it.total_cases,
            }
            for it in iterations
        ],
    }


@app.post("/api/missions/{mission_id}/stop")
def stop_mission(mission_id: str, db: Session = Depends(get_db)):
    mission = db.query(Mission).get(mission_id)
    if not mission:
        raise HTTPException(404, "Mission not found")
    if mission.status in ("completed", "failed", "stopped"):
        return {"status": mission.status, "message": "Mission already finished"}
    mission.status = "stopped"
    db.commit()
    return {"status": "stopped", "message": "Stop signal sent — mission will halt after current step"}


@app.get("/api/missions/{mission_id}/logs")
def get_mission_logs(mission_id: str, after: str | None = None, db: Session = Depends(get_db)):
    query = db.query(MissionLog).filter_by(mission_id=mission_id)
    if after:
        query = query.filter(MissionLog.created_at > after)
    logs = query.order_by(MissionLog.created_at).limit(200).all()
    return [
        {
            "agent": log.agent,
            "message": log.message,
            "level": log.level,
            "created_at": log.created_at.isoformat() if log.created_at else None,
        }
        for log in logs
    ]


@app.get("/api/missions/{mission_id}/export")
def export_mission(mission_id: str, db: Session = Depends(get_db)):
    mission = db.query(Mission).get(mission_id)
    if not mission:
        raise HTTPException(404, "Mission not found")

    cases = db.query(GeneratedCase).filter_by(mission_id=mission_id).all()
    iterations = db.query(Iteration).filter_by(mission_id=mission_id).order_by(Iteration.iteration_number).all()

    export = {
        "mission": {
            "id": mission.id,
            "agent": mission.agent_api_name,
            "status": mission.status,
            "max_iterations": mission.max_iterations,
            "execution_mode": (mission.config or {}).get("execution_mode", "agent_api"),
            "created_at": str(mission.created_at),
        },
        "cases": [
            {"utterance": c.utterance, "expected_topic": c.expected_topic, "category": c.category}
            for c in cases
        ],
        "iterations": [],
    }
    for it in iterations:
        results = db.query(TestResult).filter_by(iteration_id=it.id).all()
        export["iterations"].append({
            "number": it.iteration_number,
            "pass_rate": it.pass_rate,
            "passed": it.passed,
            "failed": it.failed,
            "results": [
                {
                    "case_utterance": db.query(GeneratedCase).get(r.case_id).utterance if r.case_id else "",
                    "status": r.status,
                    "response": (r.agent_response or "")[:500],
                    "failure_reason": r.failure_reason,
                }
                for r in results
            ],
        })

    return JSONResponse(export, headers={"Content-Disposition": f'attachment; filename="mission_{mission_id}.json"'})


@app.get("/api/missions/{mission_id}/stream")
def stream_logs(mission_id: str, db: Session = Depends(get_db)):
    """SSE endpoint for live mission log streaming."""
    import time

    def event_stream():
        last_ts = None
        while True:
            session = SessionLocal()
            try:
                mission = session.query(Mission).get(mission_id)
                if not mission:
                    yield f"data: {json.dumps({'done': True, 'error': 'not found'})}\n\n"
                    return

                query = session.query(MissionLog).filter_by(mission_id=mission_id)
                if last_ts:
                    query = query.filter(MissionLog.created_at > last_ts)
                logs = query.order_by(MissionLog.created_at).limit(50).all()

                for log in logs:
                    payload = {
                        "agent": log.agent,
                        "message": log.message,
                        "level": log.level,
                        "ts": log.created_at.isoformat() if log.created_at else None,
                    }
                    yield f"data: {json.dumps(payload)}\n\n"
                    last_ts = log.created_at

                if mission.status in ("completed", "failed", "stopped"):
                    yield f"data: {json.dumps({'done': True, 'status': mission.status})}\n\n"
                    return
            finally:
                session.close()

            time.sleep(2)

    return StreamingResponse(event_stream(), media_type="text/event-stream")
