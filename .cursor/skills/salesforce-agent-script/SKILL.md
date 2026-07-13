---
name: salesforce-agent-script
description: Comprehensive guide for writing Salesforce Agent Script for Agentforce agents. Use when building, editing, or debugging Agent Script files (.agentScript, .agent), working with Agentforce topics, actions, variables, transitions, or when the user mentions Agent Script, Agentforce Builder, hybrid reasoning, or atlas reasoning engine.
compatibility: Requires Salesforce DX (sf CLI) and a Salesforce org with Agentforce enabled.
metadata:
  author: salesforce-agentforce
  version: "1.0"
---

# Salesforce Agent Script

Agent Script is Salesforce's declarative DSL for building Agentforce agents with hybrid reasoning — combining LLM flexibility with deterministic business logic.

## Language Essentials

Agent Script is a **compiled**, **whitespace-sensitive** language. When saved, it compiles into metadata consumed by the Atlas Reasoning Engine.

### Two Instruction Types

- **Prompt instructions** (`|`): Natural language sent to the LLM for reasoning.
- **Logic instructions** (`->`/`-`): Deterministic — run every time (actions, variable sets, conditionals, transitions).

### Syntax Fundamentals

- **Key-value structure**: `key: value` — all properties follow this pattern.
- **Indentation**: Pick one style and be consistent — 2-space, 3-space, or tabs. **NEVER mix tabs and spaces** (causes `SyntaxError: You cannot mix spaces and tabs for indentation`).
- **Resource references**: `@variables.name`, `@actions.my_action`, `@topic.My_Topic`, `@outputs.result`, `@utils.transition to`, `@session.sessionID`, `@context.userProfile`.
- **Variable interpolation in prompts**: `{!@variables.my_var}` — use ONLY in template strings.
- **Variable refs in conditions/logic**: `@variables.my_var` — use WITHOUT `{!}` wrapper.
- **Action references in prompts**: `{!@actions.my_tool}` — embeds full action definition to guide LLM tool selection.
- **Ellipsis (`...`)**: LLM slot-filling — agent determines value from conversation.
- **Booleans**: Must be capitalized: `True` / `False` (Python-style).
- **Block names**: Case-sensitive: `config:` not `Config:`.

### Instruction Syntax Variants

```
instructions: "You are a helpful assistant."           # Static
instructions:| Select the best tool...                  # Inline template
instructions:->
   if @variables.name:
      | Hello {!@variables.name}!
   else:
      | Ask the user for their name.                    # Procedural (logic, conditionals)
```

Use `instructions:->` when you need conditionals, action calls, or dynamic instruction building.

### Template Expressions

Within `|` template strings, use `{!expression}`:
- `{!@variables.name}`, `{!@actions.action_name}`, `{!@variables.budget - @variables.cart_total}`
- Works in: procedural instructions, system instructions, welcome/error messages.
- Does NOT work in: `description` fields.

### Operators

| Category | Operators |
|----------|-----------|
| Comparison | `==`, `!=`, `<`, `<=`, `>`, `>=` |
| Identity | `is`, `is not` |
| Logical | `and`, `or`, `not` |
| Arithmetic | `+`, `-` |

**Note**: `else if` is **not** supported — use sequential `if` blocks.

## Script Blocks

| Block | Required | Purpose |
|-------|----------|---------|
| `config` | Yes | Agent metadata, **default_agent_user** (required; missing causes `Internal Error, try again later`) |
| `system` | Yes | Global instructions, `welcome` and `error` messages |
| `variables` | No | State (mutable/linked) |
| `language` | No | Locales |
| `connections` | No | Omni-Channel for escalation |
| `start_agent` | Yes | Entry point, topic routing |
| `topic` | Yes (1+) | Conversation focuses |

### Variables: Mutable vs Linked

- **Mutable**: Read/write. `customer_name: mutable string = ""`. Use for state.
- **Linked**: Read-only from `@session`/`@context`. `session_id: linked string` + `source: @session.sessionID`.
- **System**: Predefined, read-only. `@system_variables.user_input` = customer's most recent utterance.
- **A variable cannot be both mutable AND linked** — compilation error.

### start_agent and topic

- `start_agent` routes every user utterance. Use conditional transitions for required steps (e.g., identity verification).
- Topics have: `reasoning.instructions`, `reasoning.actions` (tools), `actions` (definitions), `before_reasoning`, `after_reasoning`, `system` (topic-level override).

**Flow of control**: All requests start at `start_agent` → instructions processed top-to-bottom → `transition to` halts current topic and starts new one → after topic completes, returns to `start_agent`.

## Actions vs Tools

| Concept | Block | Execution |
|---------|-------|-----------|
| **Actions** | `topic.actions` | Called deterministically with `run @actions.name` |
| **Tools** | `topic.reasoning.actions` | Exposed to LLM — LLM chooses when to call |

### Action Targets

| Target | Syntax |
|--------|--------|
| Salesforce Flow | `flow://FlowName` |
| Apex Class | `apex://ClassName` |
| Prompt Template | `generatePromptResponse://TemplateName` |

### Input Binding Patterns

| Pattern | Syntax | When to Use |
|---------|--------|-------------|
| LLM Slot-Filling | `with param=...` | Value from user's natural language |
| Fixed Value | `with param="value"` | Constants |
| Variable Binding | `with param=@variables.name` | Value from state |

### Key Utils

- **`@utils.transition to @topic.Name`**: One-way transition (as tool). In instructions use `transition to`.
- **`@utils.setVariables`**: LLM sets variables from user input (slot filling).
- **`@utils.escalate`**: Escalate to human (requires Omni-Channel connection).

### Conditional Availability

```
reasoning:
   actions:
      execute_transfer: @actions.execute_transfer
         available when @variables.validation_passed
         with from_account=@variables.source_account
```

Use `available when` to filter tools based on business rules.

## Minimal Working Example

```
config:
   agent_name: "HelloWorld"
   agent_label: "HelloWorld"
   description: "A minimal agent that greets users"

system:
   messages:
      welcome: "Hello! I'm a simple agent here to say hi."
      error: "Sorry, I encountered an error."
   instructions: "You are a friendly assistant who warmly greets users."

start_agent topic_selector:
   description: "Welcome users and begin friendly conversation"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message and conversation history.
      actions:
         begin_greeting: @utils.transition to @topic.greeting
            description: "Start the greeting conversation"

topic greeting:
   description: "Greets the user and engages in friendly conversation"
   reasoning:
      instructions:->
         | Greet the user warmly and ask how you can help them.
```

## Best Practices

- Keep reasoning instructions short for accuracy.
- Place conditional transitions at the top of instructions (before any prompts).
- Use `available when` to filter tools based on business rules.
- Name transitions with `go_to_` prefix.
- Store action outputs in variables when needed for conditionals or cross-topic sharing.
- Initialize variables with sensible defaults.
- Use `is None` for null checks, `== ""` for empty string checks.
- Avoid transition loops between topics.
- Write detailed, unique descriptions for topics and tools.
- Use `{!@actions.action_name}` in instructions to guide LLM tool selection.
- Keep `after_reasoning` fast — use for logging and cleanup, not main logic.

## Quick Reference

| Syntax | Purpose |
|--------|---------|
| `@variables.x` | Reference variable |
| `@actions.x` | Reference action |
| `@topic.x` | Reference topic |
| `@outputs.x` | Reference action output |
| `@utils.transition to @topic.x` | Transition (as tool) |
| `transition to @topic.x` | Transition (in instructions) |
| `@utils.setVariables` | LLM slot-filling |
| `@utils.escalate` | Escalate to human |
| `@system_variables.user_input` | Customer's most recent utterance |
| `{!@variables.x}` | Variable in template |
| `{!@actions.x}` | Action ref in template |
| `set @variables.x = value` | Set variable |
| `run @actions.x` | Call action deterministically |
| `with param=...` | LLM slot-fill |
| `available when condition` | Conditional availability |
| `instructions:->` | Procedural block |
| `instructions:\|` | Inline template |
| `#` | Comment |

## Common Errors & Solutions

| Error | Cause | Fix |
|-------|-------|-----|
| `SyntaxError: You cannot mix spaces and tabs` | Mixed indent | Use spaces-only. Configure editor. |
| `Internal Error, try again later` | Missing/invalid `default_agent_user` | Add `default_agent_user: "admin@yourorg.com"`. Query: `sf data query --query "SELECT Username FROM User WHERE Profile.Name = 'Einstein Agent User'"` |
| `Transition to undefined topic "@topic.X"` | Topic doesn't exist | Check spelling, ensure topic declared. |
| `Variables cannot be both mutable AND linked` | Conflicting modifiers | Choose one. |
| `Required fields are missing: [BundleType]` | Malformed `bundle-meta.xml` | Ensure `<bundleType>AGENT</bundleType>`. |
| `Variable names cannot contain spaces` | Spaces in name | Use snake_case. |
| Unrecognized boolean value | `true`/`false` | Use `True`/`False`. |

## Pre-Deployment Checklist

- [ ] `default_agent_user` set to valid Einstein Agent User
- [ ] No mixed tabs/spaces
- [ ] All booleans capitalized (`True`/`False`)
- [ ] All variable names snake_case
- [ ] Exactly one `start_agent` block
- [ ] At least one `topic` block
- [ ] All transitions reference existing topics
- [ ] Run `sf agent validate authoring-bundle` before publish
- [ ] Test in preview mode before activation

## Additional Resources

Load these on demand for detailed guidance:

- **Full reference** (variables, actions, tools, utils, operators, authoring modes, official links): [references/REFERENCE.md](references/REFERENCE.md)
- **Patterns** (transitions, conditionals, action chaining, filtering, workflows): [references/patterns.md](references/patterns.md)
- **Basic examples** (HelloWorld, Variables, Templates, Actions, Language, SimpleQA): [references/examples-basics.md](references/examples-basics.md)
- **Pattern examples** (Navigation, Callbacks, Workflows, Error Handling, Safety): [references/examples-patterns.md](references/examples-patterns.md)
- **Advanced examples** (Prompt Templates, Context Handling, Input Bindings, CustomerServiceAgent, Community): [references/examples-advanced.md](references/examples-advanced.md)

### External Links

- **Agent Script Recipes**: https://github.com/trailheadapps/agent-script-recipes
- **Recipe docs**: https://developer.salesforce.com/sample-apps/agent-script-recipes/getting-started/overview
- **Official reference**: https://developer.salesforce.com/docs/ai/agentforce/guide/agent-script.html
