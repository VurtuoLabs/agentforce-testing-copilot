# Agent Script Patterns

## Topic Transitions

Move execution from one topic to another with `@utils.transition to`. Transitions are one-way — the current prompt is discarded and the new topic is processed.

### LLM-Driven Transitions (as tools)

```
reasoning:
   instructions:|
      Select the tool that best matches the user's message and conversation history.
   actions:
      go_to_order:
         @utils.transition to @topic.Order_Management
         description: "Handles order lookup, refunds, order updates."
      go_to_faq:
         @utils.transition to @topic.General_FAQ
         description: "Handles FAQ lookup and common questions."
      go_to_escalation:
         @utils.transition to @topic.Escalation
         description: "Escalate to a human representative."
```

### Deterministic Transitions (in instructions)

No `@utils.` prefix when used inside `reasoning.instructions`:

```
reasoning:
   instructions:->
      if @variables.loyalty_tier == "Platinum VIP":
         transition to @topic.vip_support
```

### Transition After Action

```
reasoning:
   actions:
      create_booking: @actions.create_booking
         with hotel_name=@variables.hotel_name
         with check_in=@variables.check_in_date
         set @variables.booking_id = @outputs.booking_id
         set @variables.booking_confirmed = @outputs.success
         transition to @topic.hotel_confirmation
```

### Conditional Availability

```
reasoning:
   actions:
      go_to_escalation:
         @utils.transition to @topic.Escalation
         description: "Escalate if requested or needed."
         available when @variables.verified == True and @variables.is_business_hours == True
```

### Best Practices

- Name transitions with `go_to_` prefix.
- Provide clear descriptions.
- Place deterministic transitions at the top of instructions.
- Avoid transition loops.
- Use deterministic transitions sparingly — let LLM choose when possible.

---

## Bidirectional Navigation (Specialist Consultation)

Route to specialist topics for domain-specific processing, then return control.

### Main Topic Routes to Specialists

```
topic general_support:
   description: "General customer support entry point"
   reasoning:
      instructions:->
         | I can assist with:
           - Technical issues (I'll consult our tech specialist)
           - Billing questions (I'll consult our billing specialist)
      actions:
         consult_technical: @utils.transition to @topic.technical_specialist
         consult_billing: @utils.transition to @topic.billing_specialist
```

### Specialist Processes and Returns

```
topic technical_specialist:
   description: "Technical support specialist"
   reasoning:
      actions:
         analyze_technical: @actions.analyze_technical_issue
            with issue_description=@variables.issue_description
            set @variables.technical_assessment = @outputs.assessment
            set @variables.solution_provided = @outputs.can_resolve
            transition to @topic.general_support
```

### When to Use

- **Specialist Consultation**: Domain-specific expertise, specialist processes and returns.
- **Direct Transition**: Workflow stages (browse → book → confirm), no automatic return.

---

## Conditionals

Use `if`/`else` to deterministically control which instructions, actions, or transitions are included.

### Conditional Prompts

```
| Refer to the user by name {!@variables.member_name}.
if @variables.loyalty_tier == "Gold":
   | Thank the customer for being a Gold member.
if @variables.loyalty_tier == "Platinum VIP":
   | Thank the customer for being a Platinum VIP member.
```

Only the relevant instruction is included in the final prompt.

### Conditional Actions

```
if @variables.order_summary == "":
   run @actions.lookup_current_order
      with member_email=@variables.member_email
   set @variables.order_summary = @outputs.order_summary
| Show the user their order summary: {!@variables.order_summary}.
```

### Conditional Transitions

```
if @variables.loyalty_tier == "Platinum VIP":
   transition to @topic.vip_support
```

### if/else

```
if @variables.order_summary.days_since_order < 30:
   | The user is eligible for a return.
else:
   | The return window has passed.
```

### Combined Conditions

```
if @variables.verified == True and @variables.is_business_hours == True:
   | You can escalate to a live representative if needed.
```

### Conditional Templates with Calculations

```
if (@variables.cart_total > @variables.budget) and (@variables.budget > 0):
   | ⚠️ Cart total exceeds budget by {!@variables.cart_total - @variables.budget}
```

### Best Practices

- Keep conditions simple — break complex logic into separate variables.
- Use `is None` for null checks, `== ""` for empty strings.
- Initialize variables with defaults for reliable checks.
- Use sequential `if` blocks instead of `else if` (not supported).

---

## Action Chaining and Sequencing

Run multiple actions in guaranteed order.

### Sequential in Instructions

```
run @actions.lookup_current_order
   with member_email=@variables.member_email
   set @variables.order_summary=@outputs.order_summary
run @actions.lookup_current_user
   with member_email=@variables.member_email
   set @variables.user_profile=@outputs.profile
| Show the user their order summary and welcome them by name.
```

### Chaining After a Tool (Callbacks)

```
reasoning:
   actions:
      make_payment: @actions.process_payment
         with amount=...
         with method=@variables.payment_method
         set @variables.transaction_id = @outputs.transaction_id
         set @variables.payment_successful = @outputs.success
         # Callback 1: Send receipt
         run @actions.send_receipt
            with transaction_id=@variables.transaction_id
            with amount=@variables.payment_amount
            set @variables.receipt_sent = @outputs.sent
         # Callback 2: Award loyalty points
         run @actions.award_points
            with amount=@variables.payment_amount
            set @variables.points_awarded = @outputs.points
         # Callback 3: Log for audit
         run @actions.log_transaction
            with transaction_id=@variables.transaction_id
```

When LLM calls `make_payment`, callbacks run automatically in sequence.

**Rule**: Only one level of `run` nesting allowed (no `run` inside `run`).

### Action + Transition Chain

```
reasoning:
   actions:
      validate_user_ready:
         @actions.validate_user_ready
         with user_id=@variables.user_id
         set @variables.is_ready=@outputs.ready
         transition to @topic.analyze_issue
```

### Conditional Chaining

```
run @actions.check_eligibility
   with user_id=@variables.user_id
   set @variables.is_eligible=@outputs.eligible
if @variables.is_eligible == True:
   run @actions.fetch_offer_details
      with user_id=@variables.user_id
   set @variables.offer=@outputs.offer
   | Present the offer: {!@variables.offer}
else:
   | Explain that the user is not eligible for this offer.
```

---

## Fetch Data Before Reasoning

Run actions at the top of instructions to get current data before the prompt is constructed.

```
if @variables.order_summary == "":
   run @actions.lookup_current_order
      with member_email=@variables.member_email
   set @variables.order_summary=@outputs.order_summary
| Refer to the user by name {!@variables.member_name}.
  Show them their current order summary: {!@variables.order_summary}.
```

### Avoid Redundant Fetches

Good:

```
instructions:->
   if @variables.order_id and not @variables.order_status:
      run @actions.get_order_status
         with order_id=@variables.order_id
         set @variables.order_status = @outputs.status
```

Poor:

```
instructions:->
   # Calls action EVERY turn — wasteful
   run @actions.get_order_status
      with order_id=@variables.order_id
```

---

## Filtering with `available when`

Control which topics or reasoning actions are visible to the LLM based on conditions.

### Filter Topics

```
reasoning:
   actions:
      go_to_general:
         @utils.transition to @topic.General_Info
         description: "Gives general information about products."
      go_to_order:
         @utils.transition to @topic.Order_Management
         description: "Handles order lookup, refunds."
         available when @variables.verified == True
      go_to_escalation:
         @utils.transition to @topic.Escalation
         description: "Escalate to a human rep."
         available when @variables.verified == True and @variables.is_business_hours == True
```

### Filter Actions

```
reasoning:
   actions:
      create_return:
         @actions.create_return
         available when @variables.order_return_eligible == True and @variables.order_id != None
```

### Multi-Step Workflow Gating

```
reasoning:
   actions:
      create_account: @actions.create_account
         available when @variables.step == 1
      setup_profile: @actions.setup_profile
         available when @variables.step == 2
      configure_settings: @actions.configure_settings
         available when @variables.step == 3
      finalize_onboarding: @actions.finalize_onboarding
         available when @variables.step == 4
```

### Safety Gating

```
reasoning:
   actions:
      execute_transfer: @actions.execute_transfer
         available when @variables.validation_passed
      delete_record: @actions.delete_record
         available when @variables.delete_state == "check_dependencies_ran" and @variables.dependency_count == 0
```

### Filtering vs Conditional Transitions

| Approach | When to Use |
|----------|-------------|
| `available when` | Control which tools are available; LLM chooses among them |
| Conditional transition | Require users to complete a step; no LLM choice |

---

## Required Topic Workflow

Use conditional transitions to guarantee users pass through required steps.

```
start_agent Topic_Selector:
   reasoning:
      instructions:->
         if @variables.verified == False:
            transition to @topic.Identity
         | Select the best tool based on conversation.
      actions:
         go_to_orders:
            @utils.transition to @topic.Order_Management
            description: "Handles order lookup."
```

Works in any topic:

```
topic Order_Details:
   reasoning:
      instructions:->
         if @variables.order_id is None:
            transition to @topic.Order_Lookup
         | Help the user with their order {!@variables.order_id}.
```

---

## Input Binding Patterns

Three ways to provide action inputs, often combined in a single action:

### LLM Slot-Filling

```
with report_type=...     # LLM extracts from conversation
with start_date=...      # User provides naturally
```

### Fixed Values

```
with format="pdf"        # Constant, never changes
with include_charts=True # Default setting
```

### Variable Binding

```
with user_id=@variables.user_id         # From stored state
with start_date=@variables.start_date   # From previous turn
```

### Mixed Pattern

```
create_mixed_report: @actions.generate_report
   description: "Generate a report with NEW type but reusing stored dates."
   available when @variables.start_date != ""
   with report_type=...                    # LLM extracts
   with start_date=@variables.start_date   # From variable
   with end_date=@variables.end_date       # From variable
   with user_id=@variables.user_id         # From variable
   with format="pdf"                       # Fixed
   with include_charts=True                # Fixed
   with options=...                        # LLM extracts
```

---

## System Instruction Overrides

Override agent-level system instructions within a specific topic for different personas.

```
topic professional:
   description: "Professional business communication"
   system:
      instructions: "You are a formal business professional. Use professional language."
   reasoning:
      instructions:->
         | How may I assist you professionally?
      actions:
         return_to_general: @utils.transition to @topic.general

topic creative:
   description: "Creative brainstorming assistant"
   system:
      instructions: "You are a creative brainstorming partner. Think outside the box."
   reasoning:
      instructions:->
         | What shall we dream up together?
      actions:
         return_to_general: @utils.transition to @topic.general
```

### Priority Hierarchy

1. Topic-level `system.instructions` (highest priority)
2. Agent-level `system.instructions` (fallback)

---

## Action Description Overrides

Different topics can define the same underlying action with different descriptions to improve LLM selection:

```
# Beginner mode
topic beginner_mode:
   actions:
      perform_search:
         description: "Search the knowledge base"
         ...

# Advanced mode
topic advanced_mode:
   actions:
      perform_search:
         description: "Execute knowledge base query with advanced filters (type, date range, tags). Returns paginated results with relevance scoring."
         ...
```

---

## Action References in Instructions

Guide LLM tool selection by naming actions in instruction text:

```
reasoning:
   instructions:->
      if @variables.next_open_time:
         | We are currently OUTSIDE business hours. Support opens at {!@variables.next_open_time}.
           Create a support case using {!@actions.create_case} and share the Case Number.
      else:
         | We are currently WITHIN business hours. Help the user directly.
   actions:
      create_case: @actions.create_case
         with subject=...
```

`{!@actions.create_case}` embeds the full action definition, creating a stronger association between context and tool.

---

## Lifecycle Event Patterns

### Turn Counter

```
variables:
   turn_count: mutable number = 0

reasoning:
   instructions:->
      set @variables.turn_count = @variables.turn_count + 1
```

### Session Initialization

```
reasoning:
   instructions:->
      if @variables.turn_count == 1:
         run @actions.get_timestamp
            set @variables.session_start_time = @outputs.current_timestamp
```

### Logging with after_reasoning

```
after_reasoning:
   run @actions.log_event
      with event_type="reasoning_completed"
      with event_data="Turn {!@variables.turn_count} completed"
```

### Auto-Escalation After N Turns

```
after_reasoning:
   if @variables.num_turns > 5:
      transition to @topic.escalate_order
```

---

## Error Handling & Validation Patterns

### Validation-First Approach

```
instructions:->
   if not @variables.source_account:
      set @variables.validation_passed = False
      | Ask for the source account number.

   if @variables.transfer_amount <= 0:
      set @variables.validation_passed = False
      | Transfer amount must be greater than zero. Do NOT proceed.

   if @variables.transfer_amount > @variables.transfer_limit:
      set @variables.validation_passed = False
      | ⚠️ STOP: Amount (${!@variables.transfer_amount}) exceeds limit (${!@variables.transfer_limit}).
        Do NOT proceed.
```

### Business Rule Enforcement

```
if @variables.source_account == @variables.destination_account:
   set @variables.validation_passed = False
   | ⚠️ STOP: Cannot transfer to the same account. Ask for correct destination.
```

### Fetch-and-Validate

```
if @variables.source_account and not @variables.source_balance:
   run @actions.get_account_balance
      with account_number = @variables.source_account
      set @variables.source_balance = @outputs.balance

if @variables.source_balance < @variables.transfer_amount:
   set @variables.validation_passed = False
   | ⚠️ Insufficient funds. Available: ${!@variables.source_balance}.
```

---

## Safety & Guardrails Patterns

### Multi-Stage Deletion Safety

```
variables:
   record_id: mutable string = ""
   user_confirmed_deletion: mutable boolean = False
   dependency_count: mutable number = 0
   delete_state: mutable string = "check_dependencies"

reasoning:
   instructions:->
      if @variables.record_id == "":
         | Ask for the record ID to delete.
      if @variables.record_id != "" and @variables.user_confirmed_deletion == False:
         | Ask the user to confirm deletion.
      | If confirmed, check dependencies, then delete if no dependencies.

   actions:
      set_record_id: @utils.setVariables
         with record_id=...
      set_user_confirmation: @utils.setVariables
         with user_confirmed_deletion=True
      check_dependencies: @actions.check_dependencies
         available when @variables.delete_state == "check_dependencies" and @variables.user_confirmed_deletion == True
         with record_id = @variables.record_id
         set @variables.dependency_count = @outputs.count
         set @variables.delete_state = "check_dependencies_ran"
      delete_record: @actions.delete_record
         available when @variables.delete_state == "check_dependencies_ran" and @variables.dependency_count == 0
         with record_id = @variables.record_id
         set @variables.delete_succeeded = @outputs.success
         set @variables.delete_state = "delete_ran"
```

---

## Multi-Step Workflow Patterns

### Linear Workflow with Step Tracking

```
variables:
   step: mutable number = 1
   account_created: mutable boolean = False
   profile_completed: mutable boolean = False

reasoning:
   instructions:->
      | You are on step {!@variables.step} of 4.
      if @variables.step == 1:
         | Ask for name and email to create account.
      if @variables.step == 2 and @variables.account_created == True:
         | Collect profile preferences.
      if @variables.step == 3 and @variables.profile_completed == True:
         | Collect privacy settings.
      if @variables.step == 4:
         | Finalize onboarding.

   actions:
      create_account: @actions.create_account
         available when @variables.step == 1
         with email=...
         with name=...
         set @variables.account_created = @outputs.success
         set @variables.step = 2
         run @actions.send_verification
            with customer_id=@variables.customer_id
```

---

## Multi-Source Data Loading

Chain multiple data fetches and compute insights:

```
reasoning:
   instructions:->
      if @variables.user_id != "":
         run @actions.fetch_user_profile
            with user_id=@variables.user_id
            set @variables.user_profile = @outputs.profile
         run @actions.fetch_account_data
            with user_id=@variables.user_id
            set @variables.account_data = @outputs.account
         run @actions.fetch_order_history
            with user_id=@variables.user_id
            with limit=10
            set @variables.recent_orders = @outputs.orders

         # Compute insights from raw data
         run @actions.calculate_customer_value
            with user_id=@variables.user_id
            with orders=@variables.recent_orders
            set @variables.customer_lifetime_value = @outputs.clv
            set @variables.loyalty_status = @outputs.loyalty_tier

         | Customer Profile:
         if @variables.user_profile:
            | Name: {!@variables.user_profile.name}
              Loyalty: {!@variables.loyalty_status}
              CLV: ${!@variables.customer_lifetime_value}
```

---

## Prompt Template Pattern

Use Salesforce Prompt Templates for complex content generation:

```
topic schedule_generation:
   description: "Generates personalized schedules"
   actions:
      generate_personalized_schedule:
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

   reasoning:
      instructions:->
         | 1. Ask for email address
           2. Run {!@actions.generate_personalized_schedule}
           3. Output the schedule
      actions:
         generate_personalized_schedule: @actions.generate_personalized_schedule
            with "Input:email" = ...
```

---

## Topic Selector Strategies

The `start_agent` block is the entry point. Best practices:

- Keep it focused on routing, not business logic.
- Use `available when` to filter topics by state.
- Use conditional transitions for critical routing (e.g., identity verification).
- Write detailed, unique descriptions for each topic transition.
- Use `go_to_` prefix for transition actions.
- Start with essential topics; add gradually.

---

## Resource References in Prompts

### Variables in Prompts

```
| The order {!@variables.order_id} was placed on {!@variables.order_date}.
  Current status: {!@variables.order_status}.
```

### Actions in Prompts

```
| If the customer wants to check their order, use {!@actions.lookup_order}.
```

### Topics as Tools in Prompts

```
| If the customer needs help with returns, go to {!@actions.go_to_returns}.
```

---

## Variables Pattern

### Initialize with Defaults

```
variables:
   verified: mutable boolean = False
   order_summary: mutable string = ""
   turn_count: mutable number = 0
```

### Store Action Outputs

```
run @actions.lookup_current_order
   with member_email=@variables.member_email
   set @variables.order_summary=@outputs.order_summary
   set @variables.order_id=@outputs.order_id
```

### Share State Between Topics

Variables are global — all topics can access all variables:

```
# Set in one topic
set @variables.user_city = "San Francisco"

# Read in another topic
run @actions.Get_Current_Weather_Data
   with city=@variables.user_city
```

### Slot Filling (LLM-Determined Values)

```
reasoning:
   actions:
      capture_user_info:
         @utils.setVariables
         with first_name = ...
         with last_name = ...
         description: "Set the user's name as variables"
```

### Best Practices

- Name variables descriptively: `order_return_eligible` not `flag1`.
- Use variables as action inputs sparingly in reasoning actions — over-specifying can cause inconsistent action selection.
- In reasoning instructions, always manually assign variables to action inputs and outputs.
