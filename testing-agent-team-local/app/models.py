import uuid
from datetime import datetime, timezone

from sqlalchemy import (
    Column, String, Text, Integer, Float, Boolean, DateTime, ForeignKey, JSON,
)
from sqlalchemy.orm import relationship

from app.database import Base


def _utcnow():
    return datetime.now(timezone.utc)


def _uuid():
    return str(uuid.uuid4())


class OrgConnection(Base):
    __tablename__ = "org_connections"

    id = Column(String, primary_key=True, default=_uuid)
    instance_url = Column(String, nullable=False)
    access_token_enc = Column(Text, nullable=False)
    refresh_token_enc = Column(Text, nullable=False)
    org_id = Column(String, index=True)
    username = Column(String)
    created_at = Column(DateTime(timezone=True), default=_utcnow)

    missions = relationship("Mission", back_populates="org_connection")


class Mission(Base):
    __tablename__ = "missions"

    id = Column(String, primary_key=True, default=_uuid)
    org_connection_id = Column(String, ForeignKey("org_connections.id"), nullable=False)
    agent_api_name = Column(String, nullable=False)
    status = Column(String, default="pending")  # pending|context_fetch|generating|executing|judging|fixing|gating|deploying|activating|retesting|completed|failed|stopped
    max_iterations = Column(Integer, default=5)
    current_iteration = Column(Integer, default=0)
    config = Column(JSON, default=dict)
    error_message = Column(Text)
    created_at = Column(DateTime(timezone=True), default=_utcnow)
    updated_at = Column(DateTime(timezone=True), default=_utcnow, onupdate=_utcnow)

    org_connection = relationship("OrgConnection", back_populates="missions")
    context = relationship("MissionContext", back_populates="mission", uselist=False)
    cases = relationship("GeneratedCase", back_populates="mission")
    iterations = relationship("Iteration", back_populates="mission", order_by="Iteration.iteration_number")


class MissionContext(Base):
    __tablename__ = "mission_contexts"

    id = Column(String, primary_key=True, default=_uuid)
    mission_id = Column(String, ForeignKey("missions.id"), nullable=False, unique=True)
    script_snapshot = Column(Text)
    bot_id = Column(String)
    bot_label = Column(String)
    bundle_name = Column(String)
    bot_type = Column(String)
    revision = Column(Integer, default=1)
    context_json = Column(JSON, default=dict)
    created_at = Column(DateTime(timezone=True), default=_utcnow)

    mission = relationship("Mission", back_populates="context")


class GeneratedCase(Base):
    __tablename__ = "generated_cases"

    id = Column(String, primary_key=True, default=_uuid)
    mission_id = Column(String, ForeignKey("missions.id"), nullable=False, index=True)
    utterance = Column(Text, nullable=False)
    expected_topic = Column(String)
    expected_actions = Column(Text)
    expected_outcome = Column(Text)
    category = Column(String)
    severity = Column(String, default="medium")
    created_at = Column(DateTime(timezone=True), default=_utcnow)

    mission = relationship("Mission", back_populates="cases")
    results = relationship("TestResult", back_populates="case")


class Iteration(Base):
    __tablename__ = "iterations"

    id = Column(String, primary_key=True, default=_uuid)
    mission_id = Column(String, ForeignKey("missions.id"), nullable=False, index=True)
    iteration_number = Column(Integer, nullable=False)
    phase = Column(String, default="pending")
    pass_rate = Column(Float)
    total_cases = Column(Integer, default=0)
    passed = Column(Integer, default=0)
    failed = Column(Integer, default=0)
    started_at = Column(DateTime(timezone=True), default=_utcnow)
    completed_at = Column(DateTime(timezone=True))

    mission = relationship("Mission", back_populates="iterations")
    results = relationship("TestResult", back_populates="iteration")
    proposed_fix = relationship("ProposedFix", back_populates="iteration", uselist=False)
    deploy_job = relationship("DeployJob", back_populates="iteration", uselist=False)


class TestResult(Base):
    __tablename__ = "test_results"

    id = Column(String, primary_key=True, default=_uuid)
    iteration_id = Column(String, ForeignKey("iterations.id"), nullable=False, index=True)
    case_id = Column(String, ForeignKey("generated_cases.id"), nullable=False)
    mission_id = Column(String, ForeignKey("missions.id"), nullable=False, index=True)
    status = Column(String)  # pass|fail|error
    actual_topic = Column(String)
    actual_actions = Column(Text)
    agent_response = Column(Text)
    conversation_log = Column(Text)
    latency_ms = Column(Float)
    failure_reason = Column(Text)
    created_at = Column(DateTime(timezone=True), default=_utcnow)

    iteration = relationship("Iteration", back_populates="results")
    case = relationship("GeneratedCase", back_populates="results")
    judges = relationship("JudgeRecord", back_populates="result")


class JudgeRecord(Base):
    __tablename__ = "judge_records"

    id = Column(String, primary_key=True, default=_uuid)
    result_id = Column(String, ForeignKey("test_results.id"), nullable=False, index=True)
    judge_model = Column(String, nullable=False)
    verdict = Column(String)  # pass|fail
    reasoning = Column(Text)
    confidence = Column(Float)
    scores = Column(JSON, default=dict)
    created_at = Column(DateTime(timezone=True), default=_utcnow)

    result = relationship("TestResult", back_populates="judges")


class ProposedFix(Base):
    __tablename__ = "proposed_fixes"

    id = Column(String, primary_key=True, default=_uuid)
    iteration_id = Column(String, ForeignKey("iterations.id"), nullable=False, unique=True)
    mission_id = Column(String, ForeignKey("missions.id"), nullable=False, index=True)
    proposed_script = Column(Text)
    diff_summary = Column(Text)
    gate_status = Column(String, default="pending")  # pending|approved|rejected
    gate_reasoning = Column(Text)
    lint_passed = Column(Boolean)
    lint_errors = Column(Text)
    created_at = Column(DateTime(timezone=True), default=_utcnow)

    iteration = relationship("Iteration", back_populates="proposed_fix")


class DeployJob(Base):
    __tablename__ = "deploy_jobs"

    id = Column(String, primary_key=True, default=_uuid)
    iteration_id = Column(String, ForeignKey("iterations.id"), nullable=False, unique=True)
    mission_id = Column(String, ForeignKey("missions.id"), nullable=False, index=True)
    sf_deploy_id = Column(String)
    status = Column(String, default="pending")  # pending|deploying|polling|activating|done|failed
    error_message = Column(Text)
    created_at = Column(DateTime(timezone=True), default=_utcnow)
    completed_at = Column(DateTime(timezone=True))

    iteration = relationship("Iteration", back_populates="deploy_job")


class MissionLog(Base):
    __tablename__ = "mission_logs"

    id = Column(String, primary_key=True, default=_uuid)
    mission_id = Column(String, ForeignKey("missions.id"), nullable=False, index=True)
    level = Column(String, default="info")  # info|warn|error|step
    agent = Column(String)  # lead|context|generator|runner|judge|fix|gate|deploy
    message = Column(Text, nullable=False)
    detail = Column(JSON)
    created_at = Column(DateTime(timezone=True), default=_utcnow)
