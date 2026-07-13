# Agent Script Reference

## Ways to Write Agent Script

- **Script view:** Write directly with syntax highlighting, autocompletion, and validation.
- **Canvas view:** Script summarized into blocks; expand to view underlying script. Type `/` for expressions (e.g., if/else), `@` for resources (topics, actions, variables).
- **Chat with Agentforce:** Describe what you want; Agentforce converts to topics, actions, instructions.
- **Agentforce DX:** Generate/retrieve script into a local DX project; VS Code extension supports Agent Script.

---

## Variables

Variables let agents track information across conversation turns. All variables are defined in the global `variables` block and accessible by all topics.

### Variable Categories

- **Mutable variable**: Read/write — can be changed by the agent via `set`. Marked with `mutable` keyword.
- **Linked variable**: Read-only — value from external source (`@session`, `@context`). Cannot be modified by the agent.
- **System variable**: Predefined, prepopulated by the system.

**A variable cannot be both mutable AND linked** — this is a compilation error.

### Declaring Mutable Variables

```
variables:
   customer_name: mutable string = ""
      description: "The user's full name"
   failed_attempts: mutable number = 0
      description: "Number of failed attempts"
   is_verified: mutable boolean = False
      description: "Whether the user is verified"
   customer_data: mutable object = {}
      description: "Customer data object"
   order_ids: mutable list[string] = []
      description: "List of order IDs"
```

Slot-fill variable — LLM asks user for the value and captures it automatically:

```
   customer_name: mutable string = ...
      description: "Ask the customer for their first and last name"
```

### Declaring Linked Variables

Read-only references to external data. Value comes from session context, flows, or external systems.

```
variables:
   session_id: linked string
      source: @session.sessionID
      description: "Current session identifier"
   customer_id: linked string
      source: @context.customerId
      description: "Customer ID from context"
   user_profile: linked object
      source: @context.userProfile
      description: "User profile data"
```

Linked variables need the `@` prefix and a separate `source:` field on a new line. They cannot have a default value.

### Expanded Syntax (Alternative)

```
variables:
   member_email:
      type: string
      description: "Customer email address"
      default: ""
   verified:
      type: boolean
      description: "Whether identity is verified"
      default: False
```

### Supported Data Types

| Type | Description | Default Example |
|------|-------------|-----------------|
| `string` | Text values | `""` |
| `number` | Numeric values (integers or decimals) | `0` |
| `boolean` | True/false flags (**must be capitalized**: `True`/`False`) | `False` |
| `object` | Structured data (key-value) | `{}` |
| `date` | Calendar dates | — |
| `timestamp` | Date and time | — |
| `currency` | Money values | — |
| `id` | Unique identifiers | — |
| `list[T]` | Arrays of type T (e.g., `list[object]`, `list[string]`) | `[]` |

### Referencing Variables

- In logic: `@variables.my_var`
- In prompts: `{!@variables.my_var}`
- Nested access: `@variables.order_summary.days_since_order`
- In conditions: `if @variables.age > 0:`
- Truthiness check: `if @variables.customer_name:` (truthy if non-empty, non-zero, non-False, non-None)

### Setting Variables

```
set @variables.order_id = @outputs.order_id
set @variables.num_turns = @variables.num_turns + 1
set @variables.verified = True
set @variables.step = 2
```

### Variable Naming Rules

- snake_case recommended
- Max 80 characters
- No consecutive underscores (`__`)
- No trailing underscore
- Alphanumeric and underscores only
- Must start with a letter

### Variable Best Practices

- Use `boolean` for yes/no flags
- Use `string` for most text
- Choose the simplest type that works
- Always provide sensible defaults for mutable variables
- `False` for boolean flags, `0` for numbers not yet known, `""` for text not yet collected
- Descriptions help both developers and the LLM

### Variable Pitfalls

| Mistake | Wrong | Correct |
|---------|-------|---------|
| Both mutable AND linked | `x: mutable linked string` | Choose one: `mutable string = ""` or `linked string` with `source:` |
| Missing default for mutable | `counter: mutable number` | `counter: mutable number = 0` |
| Wrong linked syntax | `session_id: linked string = session.id` | `session_id: linked string` + `source: @session.sessionID` on next line |
| Spaces in variable names | `failed attempts: mutable number = 0` | `failed_attempts: mutable number = 0` |
| Lowercase booleans | `is_vip: mutable boolean = true` | `is_vip: mutable boolean = True` |

---

## Actions

Actions define executable tasks a topic can perform (calling a Flow, Prompt Template, or Apex class).

### Action Definition

```
actions:
   send_verification_code:
      description: "Send a verification code to the member."
      inputs:
         email: string
            description: "Customer's email address for verification"
            is_required: True
         member_number: string
            description: "Customer's membership number"
      outputs:
         verification_code: string
            description: "The generated verification code"
         member_name: string
            description: "The member's full name"
      target: "flow://Get_Verification_Code"
      require_user_confirmation: False
      include_in_progress_indicator: True
      label: "Send Verification Code"
```

### Action Properties

| Property | Required | Description |
|----------|----------|-------------|
| `description` | Optional | Purpose/behavior. Use `\|` for multiline. LLM uses this to decide when to call. |
| `inputs` | Optional | Input parameters with types and descriptions. |
| `outputs` | Optional | Output parameters with types and descriptions. |
| `target` | Required | Executable reference (see targets below). |
| `require_user_confirmation` | Optional | Boolean. Customer must confirm before action runs. |
| `include_in_progress_indicator` | Optional | Boolean. Show progress indicator. |
| `label` | Optional | Display name. Auto-generated from action name if not specified. |

### Action Targets

| Target Type | Syntax | Description |
|-------------|--------|-------------|
| Salesforce Flow | `flow://FlowName` | Most common integration method |
| Apex Class | `apex://ClassName` | Custom server-side logic |
| Prompt Template | `generatePromptResponse://TemplateName` | Invoke prompt templates, returns `promptResponse` |

### Input Properties

| Property | Description |
|----------|-------------|
| `description` | What the parameter is for (helps LLM understand usage) |
| `is_required` | Whether the input is mandatory (boolean) |

### Output Properties

| Property | Description |
|----------|-------------|
| `description` | What the output contains |
| `is_displayable` | Planner can surface content directly to user (boolean) |
| `is_used_by_planner` | Planner can read and use the output (boolean) |
| `complex_data_type_name` | Type name for complex outputs |

#### Complex Data Type Names

| Value | Use Case |
|-------|----------|
| `"lightning__recordInfoType"` | Record/object data (profiles, accounts, orders) |
| `"lightning__textType"` | Text collections (lists of strings, recommendations) |
| `"lightning__dateType"` | Date objects |

### Supported Parameter Types

`string`, `boolean`, `number`, `list[<type>]`, `object`

### Calling Actions Deterministically (in instructions)

```
run @actions.lookup_current_order
   with member_email=@variables.member_email
   set @variables.order_summary=@outputs.order_summary
```

### Exposing Actions as Tools (for LLM)

```
reasoning:
   actions:
      lookup_order: @actions.lookup_order
         with query = ...
         set @variables.order_summary=@outputs.order_summary
```

### Input Binding Patterns

| Pattern | Syntax | When to Use |
|---------|--------|-------------|
| LLM Slot-Filling | `with param=...` | Value from user's natural language |
| Fixed Value | `with param="value"` or `with param=True` | Constants, defaults |
| Variable Binding | `with param=@variables.name` | Value from state |

### Action Callbacks (run keyword)

Chain follow-up actions after primary action completes:

```
reasoning:
   actions:
      primary: @actions.primary_action
         with input=...
         set @variables.result = @outputs.data
         run @actions.follow_up_1
            with data=@variables.result
            set @variables.follow_up_result = @outputs.value
         run @actions.follow_up_2
            with data=@variables.result
```

Only one level of `run` nesting is allowed.

### Prompt Template Action Pattern

```
actions:
   generate_schedule:
      description: "Generate a personalized schedule with a prompt template."
      inputs:
         "Input:email": string
            description: "User's email address"
            is_required: True
      outputs:
         promptResponse: string
            description: "The prompt response."
            is_used_by_planner: True
            is_displayable: True
      target: "generatePromptResponse://Generate_Personalized_Schedule"
```

Prompt Template inputs follow `"Input:<FieldAPIName>"` naming convention.

### Action Naming Rules

Same as variable naming: snake_case, max 80 chars, no consecutive/trailing underscores, start with a letter.

### Action Description Best Practices

Good descriptions:
- "Retrieves current weather conditions for a specified location"
- "Sends a weather alert notification to the user"
- "Creates a support case and returns the case number"

Poor descriptions:
- "Gets weather" (too vague)
- "This action calls the weather API endpoint and returns..." (too technical)
- "" (missing)

---

## Tools (Reasoning Actions)

Tools are functions exposed to the LLM in `topic.reasoning.actions`. The LLM can choose to call them based on description and context.

### Two Action Blocks

| Block | Name | Purpose |
|-------|------|---------|
| `topic.reasoning.actions` | Reasoning actions / Tools | Available to LLM to call as needed |
| `topic.actions` | Topic actions | Called deterministically from reasoning instructions |

### Tool Syntax

```
reasoning:
   actions:
      tool_name: @actions.My_Action
         with input_param=@variables.some_var
         with another_param = ...
         set @variables.result=@outputs.result
         description: "What this tool does"
         available when @variables.condition == True
```

### Key Properties

- **`with`**: Bind input parameters. Use `...` for LLM-determined values.
- **`set`**: Assign output values to variables.
- **`description`**: Helps LLM decide when to call the tool. Can override the action definition's description.
- **`available when`**: Deterministic condition that controls tool visibility to the LLM.

### Referencing Tools in Prompts

```
| If the user wants to check their order, use {!@actions.lookup_order}.
```

This embeds the full action definition, creating a stronger LLM association.

### Chaining After a Tool

```
reasoning:
   actions:
      make_payment: @actions.process_payment
         with amount=...
         set @variables.transaction_id = @outputs.transaction_id
         run @actions.send_receipt
            with transaction_id=@variables.transaction_id
         run @actions.award_points
            with amount=@variables.payment_amount
```

### Transition as a Tool

```
reasoning:
   actions:
      go_to_orders:
         @utils.transition to @topic.Order_Management
         description: "Navigate to order management."
         available when @variables.verified == True
```

### setVariables as a Tool

```
reasoning:
   actions:
      collect_info: @utils.setVariables
         description: "Collect user information from conversation"
         with customer_name=...
         with budget=...

      set_record_id: @utils.setVariables
         description: "Set the record ID"
         with record_id=...

      set_confirmation: @utils.setVariables
         description: "Confirm user's intent"
         with user_confirmed_deletion=True
```

### Topic as a Tool

Reference a topic directly so LLM can transition:

```
reasoning:
   actions:
      order_help: @topic.Order_Management
         description: "Handles order-related queries."
```

---

## Reasoning Instructions

The `reasoning.instructions` block is processed top-to-bottom. Logic runs deterministically; prompts are concatenated into the final LLM prompt.

### Instruction Syntax Variants

```
# Static string
instructions: "You are a helpful assistant."

# Inline template
instructions:|
   Select the best tool based on the user's message.

# Procedural (supports logic, actions, conditionals, templates)
instructions:->
   if @variables.name:
      | Hello {!@variables.name}!
   run @actions.fetch_data
      with id=@variables.id
   | Help the user with their request.
```

### Prompt Instructions (|)

```
| Tell the user their order {!@variables.order_id} is on the way.
| Expected delivery: {!@variables.delivery_date}.
```

### Logic in Procedural Instructions

```
instructions:->
   set @variables.num_turns = @variables.num_turns + 1

   if @variables.order_id and not @variables.order_status:
      run @actions.get_order_status
         with order_id=@variables.order_id
         set @variables.order_status = @outputs.status

   | Order {!@variables.order_id} status: {!@variables.order_status}
```

### Conditional Instruction Branches

```
instructions:->
   if @variables.order_status == "pending":
      | Order is being processed. Estimated 1-2 business days.

   if @variables.order_status == "shipped":
      | Order shipped! Tracking: {!@variables.tracking_number}

   if @variables.order_status == "delivered":
      | Order delivered. Confirm receipt with customer.

   if @variables.order_status == "cancelled":
      | Order cancelled. Check refund status. Offer new order.
```

### Variable Interpolation in Prompts

Use `{!@variables.var_name}` to inject variable values into prompt text.

### Template Calculations

```
| Budget remaining: {!@variables.budget - @variables.cart_total}
| Cart exceeds budget by {!@variables.cart_total - @variables.budget}
```

---

## Conditional Expressions

`if`/`else` blocks deterministically control which instructions are included.

```
if @variables.loyalty_tier == "Gold":
   | Thank you for being a Gold member!
else:
   | Welcome! Consider joining our loyalty program.
```

**Important**: `else if` is NOT supported. Use sequential `if` blocks:

```
if @variables.tier == "Gold":
   | Gold member greeting.
if @variables.tier == "Platinum":
   | Platinum member greeting.
```

### Combining Conditions

```
if @variables.verified == True and @variables.is_business_hours == True:
   | You can escalate to a live representative.
```

### Truthiness Checks

```
if @variables.customer_name:
   | Hello {!@variables.customer_name}!
else:
   | Ask for the customer's name.
```

### Null vs Empty Checks

- `@variables.value is None` — variable has no value assigned
- `@variables.value == ""` — variable has an empty string
- `not @variables.value` — falsy check (None, empty string, 0, False)

---

## Before and After Reasoning

### `after_reasoning` Block

Runs after the reasoning loop exits, every request. Can contain logic, actions, transitions. Cannot use `|` pipe.

```
after_reasoning:
   run @actions.log_event
      with event_type="reasoning_completed"
      with event_data="Turn {!@variables.turn_count} completed"
```

Use for: Logging, cleanup, analytics, auto-escalation.

```
after_reasoning:
   if @variables.num_turns > 5:
      transition to @topic.escalate_order
```

### `before_reasoning` Block

Same syntax/capability as `after_reasoning`. Functionally equivalent to adding logic at the beginning of instructions.

**Note**: If a topic transitions to a new topic mid-execution, the `after_reasoning` block of the original topic does NOT run.

In `after_reasoning`, use `transition to` (not `@utils.transition to`).

### Lifecycle Comparison

| Aspect | `instructions:->` | `after_reasoning` |
|--------|-------------------|-------------------|
| **When** | During reasoning | After reasoning |
| **Purpose** | Setup, init, build instructions | Cleanup, log |
| **Actions** | Yes | Yes |
| **Templates (`\|`)** | Yes | No |
| **Affects response** | Directly | No |

---

## Utils

### `@utils.transition to`

One-way transition to another topic. Discards current prompt.

```
# In reasoning instructions (deterministic)
if @variables.verified == False:
   transition to @topic.Identity

# As a tool (LLM chooses)
reasoning:
   actions:
      go_to_orders:
         @utils.transition to @topic.Order_Management
         description: "Handle order queries."

# After an action (automatic)
reasoning:
   actions:
      create_booking: @actions.create_booking
         with hotel_name=...
         set @variables.booking_id = @outputs.booking_id
         transition to @topic.hotel_confirmation
```

### `@utils.setVariables`

LLM sets variable values from user conversation (slot filling).

```
reasoning:
   actions:
      capture_user_info: @utils.setVariables
         description: "Capture the user's name"
         with first_name = ...
         with last_name = ...

      collect_all: @utils.setVariables
         description: "Collect all transfer details"
         with source_account = ...
         with destination_account = ...
         with transfer_amount = ...

      set_flag: @utils.setVariables
         description: "Confirm user's intent"
         with survey_completed = True
```

Can mix LLM slot-filling (`...`) with fixed values in one call.

### `@utils.escalate`

Escalate to a human agent. Requires Omni-Channel connection.

```
reasoning:
   actions:
      escalate_to_human:
         @utils.escalate
         description: "Transfer to a human representative."
```

`escalate` is a reserved keyword.

---

## Supported Operators

| Category | Operator | Description | Example |
|----------|----------|-------------|---------|
| Comparison | `==` | Equal to | `@variables.count == 10` |
| | `!=` | Not equal to | `@variables.status != "done"` |
| | `<` | Less than | `@variables.age < 18` |
| | `<=` | Less than or equal | `@variables.score <= 100` |
| | `>` | Greater than | `@variables.count > 0` |
| | `>=` | Greater than or equal | `@variables.total >= 50` |
| Identity | `is` | Identity check | `@variables.value is None` |
| | `is not` | Negated identity | `@variables.data is not None` |
| Logical | `and` | Logical AND | `@variables.a and @variables.b` |
| | `or` | Logical OR | `@variables.x or @variables.y` |
| | `not` | Logical NOT | `not @variables.flag` |
| Arithmetic | `+` | Addition | `@variables.count + 1` |
| | `-` | Subtraction | `@variables.total - 5` |

---

## System Block

Contains agent-level instructions and required messages.

### Required Messages

- `welcome`: Displayed when the conversation starts.
- `error`: Displayed when an error occurs.

### Topic-Level System Override

A topic can override agent-level system instructions with its own `system` block:

```
topic Technical_Support:
   system:
      instructions: "You are a technical support specialist. Use precise technical language."
   reasoning:
      instructions:->
         | How can I assist you with technical issues?
```

Priority: Topic-level system > Agent-level system (fallback).

---

## Language Block

Configures which languages the agent supports:

```
language:
   default_locale: "en_US"
   additional_locales: "es_MX,fr,de"
```

---

## Connection Block

Required for escalation via Omni-Channel.

```
connection messaging:
   outbound_route_type: "queue"
   outbound_route_name: "Support_Queue"
```

---

## Config Block

```
config:
   agent_name: "My_Agent"
   agent_label: "My Agent"
   agent_type: "AgentforceEmployeeAgent"
   description: "What this agent does"
   default_agent_user: "agent@example.com"
```

| Property | Required | Description |
|----------|----------|-------------|
| `agent_name` | Yes | Internal identifier (snake_case, no spaces) |
| `agent_label` | Yes | Human-readable display name |
| `default_agent_user` | **Yes** | Einstein Agent User for permission context. Missing causes `Internal Error, try again later`. |
| `description` | Yes | Brief explanation of the agent's purpose |
| `agent_type` | No | Agent type (e.g., `"AgentforceEmployeeAgent"`) |

To find valid agent users: `sf data query --query "SELECT Username FROM User WHERE Profile.Name = 'Einstein Agent User'"`

### Naming Rules

Agent names, topic names, action names, and variable names:
- Only letters, numbers, and underscores
- Must start with a letter
- Cannot end with an underscore
- Cannot have consecutive underscores
- Maximum length: 80 characters
- **No spaces** (use snake_case)
- **Case-sensitive**: `config:` not `Config:`

### Indentation

Agent Script uses whitespace indentation (like Python). Pick one style and be consistent:
- 2-space indent — works
- 3-space indent — works
- Tabs — works

**NEVER mix tabs and spaces in the same file.** This causes: `SyntaxError: You cannot mix spaces and tabs for indentation`

Configure your editor to use spaces-only for `.agent` files and search-and-replace tab characters before deploying.

---

## Common Errors & Solutions

| Error | Cause | Fix |
|-------|-------|-----|
| `SyntaxError: You cannot mix spaces and tabs` | Mixed indent characters | Use one style throughout. Configure editor for spaces-only. |
| `Internal Error, try again later` | Missing/invalid `default_agent_user` | Set `default_agent_user` to a valid Einstein Agent User. |
| `Transition to undefined topic "@topic.X"` | Topic doesn't exist | Check spelling. Ensure topic is declared. |
| `Variables cannot be both mutable AND linked` | Conflicting modifiers | Choose `mutable` (writable) or `linked` (read-only). |
| `Required fields are missing: [BundleType]` | Malformed `bundle-meta.xml` | Ensure XML has `<bundleType>AGENT</bundleType>`. |
| `Variable names cannot contain spaces` | Spaces in name | Use snake_case: `failed_attempts` not `failed attempts`. |
| Unrecognized boolean value | `true`/`false` (lowercase) | Use `True`/`False` (capitalized, Python-style). |

---

## Pre-Deployment Checklist

**Configuration (Required):**
- [ ] `default_agent_user` set to valid Einstein Agent User
- [ ] `agent_name` uses valid identifier (snake_case)

**Syntax (Required):**
- [ ] No mixed tabs/spaces (consistent throughout)
- [ ] All booleans capitalized (`True`/`False`)
- [ ] All variable names use snake_case

**Structure (Required):**
- [ ] Exactly one `start_agent` block
- [ ] At least one `topic` block
- [ ] All transitions reference existing topics

**Validation:**
- [ ] Run `sf agent validate authoring-bundle` before publish
- [ ] Test in preview mode before activation

---

## Official Documentation Links

| Topic | Link |
|-------|------|
| Get to Know Agent Script | https://help.salesforce.com/s/articleView?id=ai.agent_script.htm |
| How Agents Work (Atlas) | https://help.salesforce.com/s/articleView?id=ai.agent_builder_reasoning_engine.htm |
| Building in Canvas View | https://help.salesforce.com/s/articleView?id=ai.agent_canvas.htm |
| Parts of a Topic | https://help.salesforce.com/s/articleView?id=ai.agent_topics.htm |
| Topic Routing | https://help.salesforce.com/s/articleView?id=ai.agent_topics_routing.htm |
| How Instructions Resolve | https://help.salesforce.com/s/articleView?id=ai.agent_topics_instructions_resolve.htm |
| Manage Variables | https://help.salesforce.com/s/articleView?id=ai.agent_builder_variables.htm |

**Developer docs:** https://developer.salesforce.com/docs/ai/agentforce/guide/agent-script.html
