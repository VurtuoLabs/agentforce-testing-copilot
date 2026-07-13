# Agent Script Examples — Patterns

Navigation, workflow, and safety pattern examples from [agent-script-recipes](https://github.com/trailheadapps/agent-script-recipes).

---

## Action Callbacks (Payment Processing)

Demonstrates action chaining with `run` keyword for multi-step post-action processing.

```
config:
   agent_name: "ActionCallbacks"
   agent_label: "ActionCallbacks"
   agent_type: "AgentforceEmployeeAgent"
   description: "Processes payments with post-action callbacks"

variables:
   payment_amount: mutable number = 0
      description: "Payment amount"
   payment_method: mutable string = ""
      description: "Payment method used"
   transaction_id: mutable string = ""
      description: "Transaction ID from payment"
   payment_successful: mutable boolean = False
      description: "Whether payment succeeded"
   receipt_sent: mutable boolean = False
      description: "Whether receipt was sent"
   points_awarded: mutable number = 0
      description: "Loyalty points awarded"

system:
   messages:
      welcome: "I'll help you process your payment securely."
      error: "Payment processing error. Please try again."
   instructions: "You are a payment processing assistant."

start_agent topic_selector:
   description: "Welcome users and begin payment processing"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         go_to_payment: @utils.transition to @topic.payment_processing
            description: "User wants to make a payment"

topic payment_processing:
   description: "Handles payment requests with callbacks"

   actions:
      process_payment:
         description: "Processes a payment transaction"
         inputs:
            amount: number
               description: "The payment amount"
            method: string
               description: "The payment method"
         outputs:
            transaction_id: string
               description: "Unique transaction identifier"
            success: boolean
               description: "Whether payment succeeded"
         target: "flow://ProcessPayment"

      send_receipt:
         description: "Sends payment receipt"
         inputs:
            transaction_id: string
               description: "Transaction ID for the receipt"
            amount: number
               description: "Payment amount for the receipt"
         outputs:
            sent: boolean
               description: "Whether receipt was sent"
         target: "flow://SendReceipt"

      award_points:
         description: "Awards loyalty points"
         inputs:
            amount: number
               description: "Payment amount for points calculation"
         outputs:
            points: number
               description: "Points awarded"
         target: "flow://AwardLoyaltyPoints"

      log_transaction:
         description: "Logs transaction for audit"
         inputs:
            transaction_id: string
               description: "Transaction ID to log"
         outputs:
            success: boolean
               description: "Whether logged successfully"
         target: "flow://LogTransaction"

   reasoning:
      instructions:->
         if not @variables.transaction_id:
            | Store the amount and method first, then process the payment.
              - Amount: ${!@variables.payment_amount}
              - Method: {!@variables.payment_method}
         else:
            | Payment processed:
              - Transaction: {!@variables.transaction_id}
              - Success: {!@variables.payment_successful}
              - Receipt sent: {!@variables.receipt_sent}
              - Points: {!@variables.points_awarded}

      actions:
         set_payment_info: @utils.setVariables
            with payment_amount=...
            with payment_method=...
         make_payment: @actions.process_payment
            with amount=...
            with method=@variables.payment_method
            set @variables.transaction_id = @outputs.transaction_id
            set @variables.payment_successful = @outputs.success
            run @actions.send_receipt
               with transaction_id=@variables.transaction_id
               with amount=@variables.payment_amount
               set @variables.receipt_sent = @outputs.sent
            run @actions.award_points
               with amount=@variables.payment_amount
               set @variables.points_awarded = @outputs.points
            run @actions.log_transaction
               with transaction_id=@variables.transaction_id
```

---

## Multi-Topic Navigation (Hotel Booking)

Demonstrates multiple topics, transitions, and state sharing across topics.

```
config:
   agent_name: "MultiTopicNavigation"
   agent_label: "MultiTopicNavigation"
   agent_type: "AgentforceEmployeeAgent"
   description: "Hotel booking with multi-topic navigation"

variables:
   hotel_name: mutable string = ""
      description: "Selected hotel name"
   check_in_date: mutable string = ""
      description: "Check-in date"
   check_out_date: mutable string = ""
      description: "Check-out date"
   booking_id: mutable string = ""
      description: "Booking confirmation ID"
   booking_confirmed: mutable boolean = False
      description: "Whether booking is confirmed"

system:
   messages:
      welcome: "Welcome to our hotel booking service!"
      error: "Something went wrong. Please try again."
   instructions: "You are a hotel booking assistant."

start_agent topic_selector:
   description: "Welcome users and determine their hotel service needs"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         browse_hotels: @utils.transition to @topic.hotel_browse
            description: "Browse and search for available hotels"
         hotel_booking: @utils.transition to @topic.hotel_booking
            description: "Book a hotel"
         view_booking: @utils.transition to @topic.hotel_confirmation
            description: "View existing booking confirmations"
            available when @variables.booking_confirmed == True

topic hotel_browse:
   description: "Browse available hotels and view information"

   actions:
      search_hotels:
         description: "Search for available hotels"
         inputs:
            location: string
               description: "City or location to search"
            check_in: string
               description: "Check-in date (YYYY-MM-DD)"
            check_out: string
               description: "Check-out date (YYYY-MM-DD)"
         outputs:
            hotels: list[object]
               description: "List of available hotels"
               complex_data_type_name: "lightning__recordInfoType"
         target: "flow://SearchHotels"

   reasoning:
      instructions:->
         | Help users find the perfect hotel.
           Ensure you know: location, check-in date, check-out date.
           Use {!@actions.search_hotels} to find hotels.
      actions:
         search_hotels: @actions.search_hotels
            with location=...
            with check_in=...
            with check_out=...

topic hotel_booking:
   description: "Book hotel"

   actions:
      create_booking:
         description: "Creates a hotel reservation"
         inputs:
            hotel_name: string
               description: "Name of the hotel"
            check_in: string
               description: "Check-in date (YYYY-MM-DD)"
            check_out: string
               description: "Check-out date (YYYY-MM-DD)"
         outputs:
            booking_id: string
               description: "Booking confirmation ID"
            success: boolean
               description: "Whether booking was created"
         target: "flow://CreateBooking"

   reasoning:
      instructions:->
         | Confirm booking details before creating:
           - Hotel: {!@variables.hotel_name}
           - Check-in: {!@variables.check_in_date}
           - Check-out: {!@variables.check_out_date}
           Ask user to confirm, then use {!@actions.create_booking}.
      actions:
         collect_booking_info: @utils.setVariables
            description: "Save the hotel name and travel dates"
            with hotel_name=...
            with check_in_date=...
            with check_out_date=...
         create_booking: @actions.create_booking
            with hotel_name=@variables.hotel_name
            with check_in=@variables.check_in_date
            with check_out=@variables.check_out_date
            set @variables.booking_id = @outputs.booking_id
            set @variables.booking_confirmed = @outputs.success
            transition to @topic.hotel_confirmation

topic hotel_confirmation:
   description: "Confirm booking and provide details"
   reasoning:
      instructions:->
         | Booking confirmed!
           - Booking ID: {!@variables.booking_id}
           - Hotel: {!@variables.hotel_name}
           - Check-in: {!@variables.check_in_date}
           - Check-out: {!@variables.check_out_date}
           Ask if they need anything else.
      actions:
         start_new_booking: @utils.transition to @topic.hotel_browse
            description: "Start a new hotel search"
```

---

## Bidirectional Navigation (Specialist Consultation)

Demonstrates routing to specialist topics and returning with results.

```
config:
   agent_name: "BidirectionalNavigation"
   agent_label: "BidirectionalNavigation"
   agent_type: "AgentforceEmployeeAgent"
   description: "Specialist consultation with bidirectional navigation"

variables:
   issue_type: mutable string = ""
      description: "Type of issue"
   issue_description: mutable string = ""
      description: "Description of the issue"
   customer_id: mutable string = ""
      description: "Customer ID"
   technical_assessment: mutable string = ""
      description: "Technical specialist assessment"
   solution_provided: mutable boolean = False
      description: "Whether solution was provided"
   billing_analysis: mutable string = ""
      description: "Billing specialist analysis"
   billing_resolved: mutable boolean = False
      description: "Whether billing issue resolved"

system:
   messages:
      welcome: "Welcome to Customer Support!"
      error: "Something went wrong."
   instructions: "You are a customer support agent who routes to specialists."

start_agent topic_selector:
   description: "Routes to general support"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         go_support: @utils.transition to @topic.general_support
            description: "Route to general support"

topic general_support:
   description: "General customer support entry point"
   reasoning:
      instructions:->
         | I can assist with:
           - Technical issues
           - Billing questions
           - General inquiries

         if @variables.technical_assessment:
            | Technical assessment: {!@variables.technical_assessment}
         if @variables.billing_analysis:
            | Billing analysis: {!@variables.billing_analysis}

      actions:
         collect_issue: @utils.setVariables
            description: "Collect issue details"
            with issue_description=...
            with customer_id=...
         consult_technical: @utils.transition to @topic.technical_specialist
            description: "Route to technical specialist"
         consult_billing: @utils.transition to @topic.billing_specialist
            description: "Route to billing specialist"

topic technical_specialist:
   description: "Technical support specialist"

   actions:
      analyze_technical_issue:
         description: "Perform technical analysis"
         inputs:
            issue_description: string
               description: "Description of the technical issue"
         outputs:
            assessment: string
               description: "Technical assessment"
            can_resolve: boolean
               description: "Whether issue can be resolved"
         target: "flow://AnalyzeTechnicalIssue"

   reasoning:
      instructions:->
         | Technical Specialist here! Analyzing your issue.
           Issue: {!@variables.issue_description}
      actions:
         analyze_technical: @actions.analyze_technical_issue
            with issue_description=@variables.issue_description
            set @variables.technical_assessment = @outputs.assessment
            set @variables.solution_provided = @outputs.can_resolve
            transition to @topic.general_support

topic billing_specialist:
   description: "Billing specialist"

   actions:
      analyze_billing_issue:
         description: "Analyze billing inquiry"
         inputs:
            issue_description: string
               description: "Billing issue description"
            customer_id: string
               description: "Customer ID"
         outputs:
            analysis: string
               description: "Billing analysis"
            resolved: boolean
               description: "Whether resolved"
         target: "flow://AnalyzeBillingIssue"

   reasoning:
      instructions:->
         | Billing Specialist here! Reviewing your account.
           Customer ID: {!@variables.customer_id}
           Issue: {!@variables.issue_description}
      actions:
         analyze_billing: @actions.analyze_billing_issue
            with issue_description=@variables.issue_description
            with customer_id=@variables.customer_id
            set @variables.billing_analysis = @outputs.analysis
            set @variables.billing_resolved = @outputs.resolved
            transition to @topic.general_support
```

---

## Error Handling & Validation (Bank Transfer)

Demonstrates comprehensive validation, guard clauses, and conditional action availability.

```
config:
   agent_name: "ErrorHandling"
   agent_label: "ErrorHandling"
   agent_type: "AgentforceEmployeeAgent"
   description: "Bank transfer with comprehensive validation"

variables:
   source_account: mutable string = ""
      description: "Account to transfer from"
   destination_account: mutable string = ""
      description: "Account to transfer to"
   transfer_amount: mutable number = 0
      description: "Amount to transfer"
   source_balance: mutable number = 0
      description: "Balance of source account"
   transfer_limit: mutable number = 10000
      description: "Maximum allowed transfer amount"
   validation_passed: mutable boolean = False
      description: "Whether all validations passed"
   validation_information: mutable string = ""
      description: "Human readable validation info"

system:
   messages:
      welcome: "I can help you with bank transfers."
      error: "Transfer error. Please try again."
   instructions: "You are a banking assistant that processes transfers safely."

start_agent topic_selector:
   description: "Routes to transfer processing"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         go_transfer: @utils.transition to @topic.transfer_processing
            description: "Process a bank transfer"

topic transfer_processing:
   description: "Handles bank transfers with validation"

   actions:
      get_account_balance:
         description: "Get account balance"
         inputs:
            account_number: string
               description: "Account number to check"
         outputs:
            balance: number
               description: "Current account balance"
         target: "flow://GetAccountBalance"

      execute_transfer:
         description: "Execute a bank transfer"
         inputs:
            from_account: string
               description: "Source account"
            to_account: string
               description: "Destination account"
            amount: number
               description: "Transfer amount"
         outputs:
            success: boolean
               description: "Whether transfer succeeded"
            transaction_id: string
               description: "Transaction ID"
         target: "flow://ExecuteTransfer"

   reasoning:
      instructions:->
         | Collect transfer details using {!@actions.store_details}.

         if not @variables.source_account:
            set @variables.validation_passed = False
            | Ask for the source account number.

         if @variables.source_account and not @variables.destination_account:
            set @variables.validation_passed = False
            | Ask for the destination account number.

         if @variables.transfer_amount <= 0:
            set @variables.validation_passed = False
            | Transfer amount must be greater than zero.

         if @variables.transfer_amount > @variables.transfer_limit:
            set @variables.validation_passed = False
            | ⚠️ STOP: Amount (${!@variables.transfer_amount}) exceeds limit (${!@variables.transfer_limit}).
              Do NOT proceed.

         if @variables.source_account and not @variables.source_balance:
            run @actions.get_account_balance
               with account_number = @variables.source_account
               set @variables.source_balance = @outputs.balance

         if @variables.source_balance < @variables.transfer_amount:
            set @variables.validation_passed = False
            | ⚠️ Insufficient funds. Available: ${!@variables.source_balance}.

         if @variables.source_account == @variables.destination_account:
            set @variables.validation_passed = False
            | ⚠️ Cannot transfer to the same account.

         if @variables.source_account and @variables.destination_account and @variables.transfer_amount > 0:
            if @variables.source_balance >= @variables.transfer_amount:
               if @variables.source_account != @variables.destination_account:
                  if @variables.transfer_amount <= @variables.transfer_limit:
                     set @variables.validation_passed = True

         | If validation passed, execute using {!@actions.execute_transfer}.

      actions:
         store_details: @utils.setVariables
            with source_account=...
            with destination_account=...
            with transfer_amount=...
         get_balance: @actions.get_account_balance
            with account_number=...
            set @variables.source_balance = @outputs.balance
         execute_transfer: @actions.execute_transfer
            available when @variables.validation_passed
            with from_account=@variables.source_account
            with to_account=@variables.destination_account
            with amount=@variables.transfer_amount
```

---

## Multi-Step Workflow (Customer Onboarding)

Demonstrates step-by-step workflows with `available when` gating and action chaining.

```
config:
   agent_name: "MultiStepWorkflows"
   agent_label: "MultiStepWorkflows"
   agent_type: "AgentforceEmployeeAgent"
   description: "Customer onboarding workflow"

variables:
   customer_email: mutable string = ""
      description: "Customer's email"
   customer_id: mutable string = ""
      description: "Generated customer ID"
   account_created: mutable boolean = False
      description: "Whether account was created"
   profile_completed: mutable boolean = False
      description: "Whether profile is set up"
   preferences_set: mutable boolean = False
      description: "Whether preferences are configured"
   onboarding_complete: mutable boolean = False
      description: "Whether onboarding is done"
   verification_token: mutable string = ""
      description: "Email verification token"
   step: mutable number = 1
      description: "Current onboarding step"

system:
   messages:
      welcome: "Welcome! Let's get you set up."
      error: "Something went wrong during onboarding."
   instructions: "You are an onboarding assistant."

start_agent topic_selector:
   description: "Routes to onboarding"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         go_onboard: @utils.transition to @topic.onboarding
            description: "Start customer onboarding"

topic onboarding:
   description: "Handles 4-step customer onboarding"

   actions:
      create_account:
         description: "Creates a new customer account"
         inputs:
            email: string
               description: "Customer's email"
            name: string
               description: "Customer's full name"
         outputs:
            customer_id: string
               description: "New customer ID"
            success: boolean
               description: "Whether account was created"
            customer_email: string
               description: "Customer email"
         target: "flow://CreateCustomerAccount"

      send_verification:
         description: "Sends email verification"
         inputs:
            customer_id: string
               description: "Customer ID"
            email: string
               description: "Email address"
         outputs:
            token: string
               description: "Verification token"
            sent: boolean
               description: "Whether email was sent"
         target: "flow://SendVerificationEmail"

      setup_profile:
         description: "Creates customer profile"
         inputs:
            customer_id: string
               description: "Customer ID"
            preferences: string
               description: "Preferences as JSON"
         outputs:
            profile_id: string
               description: "Profile ID"
            success: boolean
               description: "Whether profile was set up"
         target: "flow://SetupCustomerProfile"

      configure_settings:
         description: "Sets account privacy settings"
         inputs:
            customer_id: string
               description: "Customer ID"
            settings: string
               description: "Privacy settings as JSON"
         outputs:
            success: boolean
               description: "Whether settings were configured"
         target: "flow://ConfigureAccountSettings"

      finalize_onboarding:
         description: "Marks onboarding complete"
         inputs:
            customer_id: string
               description: "Customer ID"
         outputs:
            success: boolean
               description: "Whether finalized"
            welcome_sent: boolean
               description: "Whether welcome email was sent"
         target: "flow://FinalizeOnboarding"

   reasoning:
      instructions:->
         | You are on step {!@variables.step} of 4.
         if @variables.step == 1:
            | Ask for name and email to create account.
         if @variables.step == 2 and @variables.account_created == True:
            | Collect notification preferences, language, and timezone.
         if @variables.step == 3 and @variables.profile_completed == True:
            | Collect privacy settings (data sharing, marketing, visibility).
         if @variables.step == 4 and @variables.preferences_set == True:
            | Run {!@actions.finalize_onboarding} to complete onboarding.

      actions:
         create_account: @actions.create_account
            available when @variables.step == 1
            with email=...
            with name=...
            set @variables.customer_id = @outputs.customer_id
            set @variables.account_created = @outputs.success
            set @variables.customer_email = @outputs.customer_email
            set @variables.step = 2
            run @actions.send_verification
               with customer_id = @variables.customer_id
               with email = @variables.customer_email
               set @variables.verification_token = @outputs.token

         setup_profile: @actions.setup_profile
            available when @variables.step == 2
            with customer_id = @variables.customer_id
            with preferences = ...
            set @variables.profile_completed = @outputs.success
            set @variables.step = 3

         configure_settings: @actions.configure_settings
            available when @variables.step == 3
            with customer_id = @variables.customer_id
            with settings = ...
            set @variables.preferences_set = @outputs.success
            set @variables.step = 4

         finalize_onboarding: @actions.finalize_onboarding
            available when @variables.step == 4
            with customer_id = @variables.customer_id
            set @variables.onboarding_complete = @outputs.success
```

---

## Safety & Guardrails (Record Deletion)

Demonstrates multi-stage validation for destructive operations.

```
config:
   agent_name: "SafetyAndGuardrails"
   agent_label: "SafetyAndGuardrails"
   agent_type: "AgentforceEmployeeAgent"
   description: "Safe record deletion with multi-stage validation"

variables:
   record_id: mutable string = ""
      description: "Record ID to delete"
   user_confirmed_deletion: mutable boolean = False
      description: "Whether user confirmed deletion"
   dependency_count: mutable number = 0
      description: "Number of dependent records"
   delete_succeeded: mutable boolean = False
      description: "Whether deletion succeeded"
   delete_state: mutable string = "check_dependencies"
      description: "State of the deletion process"

system:
   messages:
      welcome: "I can help with data management. Deletions require confirmation."
      error: "Data management error."
   instructions: "You are a data management assistant. Always require confirmation before deletions."

start_agent topic_selector:
   description: "Routes to data management"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
         If continuing a data management conversation, route to {!@actions.begin_data_management}.
      actions:
         begin_data_management: @utils.transition to @topic.data_management
            description: "Route to data management"

topic data_management:
   description: "Handles record deletion with safety checks"

   actions:
      check_dependencies:
         description: "Checks if a record has dependencies"
         inputs:
            record_id: string
               description: "Record ID to check"
         outputs:
            count: number
               description: "Number of dependent records"
         target: "flow://CheckDependencies"

      delete_record:
         description: "Deletes a record permanently"
         inputs:
            record_id: string
               description: "Record ID to delete"
         outputs:
            success: boolean
               description: "Whether deletion succeeded"
         target: "flow://DeleteRecord"

   reasoning:
      instructions:->
         if @variables.record_id == "":
            | Ask for the record ID to delete. Use {!@actions.set_record_id} to save it.

         if @variables.record_id != "" and @variables.user_confirmed_deletion == False:
            | Ask user to confirm deletion. Use {!@actions.set_user_confirmation} to save confirmation.

         | If confirmed, check dependencies using {!@actions.check_dependencies}.
           If no dependencies, delete using {!@actions.delete_record}.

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

## After Reasoning (Lifecycle Events)

Demonstrates `after_reasoning` for logging and turn tracking.

```
config:
   agent_name: "AfterReasoning"
   agent_label: "AfterReasoning"
   agent_type: "AgentforceEmployeeAgent"
   description: "Demonstrates reasoning lifecycle events"

variables:
   turn_count: mutable number = 0
      description: "Number of conversation turns"
   session_start_time: mutable string = ""
      description: "When the session started"

system:
   messages:
      welcome: "Hello! I'm tracking our conversation."
      error: "Something went wrong."
   instructions: "You are a helpful assistant that tracks conversation metrics."

start_agent topic_selector:
   description: "Routes to conversation topic"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         go_conversation: @utils.transition to @topic.conversation
            description: "Start conversation"

topic conversation:
   description: "Conversation with lifecycle event tracking"

   actions:
      get_timestamp:
         description: "Get current timestamp"
         outputs:
            current_timestamp: string
               description: "Current timestamp in ISO 8601 format"
         target: "flow://GetCurrentTimestamp"

      log_event:
         description: "Log an event"
         inputs:
            event_type: string
               description: "Type of event"
            event_data: string
               description: "Event details"
         outputs:
            logged: boolean
               description: "Whether event was logged"
         target: "flow://LogEvent"

   reasoning:
      instructions:->
         set @variables.turn_count = @variables.turn_count + 1

         if @variables.turn_count == 1:
            run @actions.get_timestamp
               set @variables.session_start_time = @outputs.current_timestamp

         run @actions.log_event
            with event_type="reasoning_started"
            with event_data="Turn: {!@variables.turn_count}"

         | Respond to the user showing:
           - Session Start Time: {!@variables.session_start_time}
           - Current Turn Count: {!@variables.turn_count}

   after_reasoning:
      run @actions.log_event
         with event_type="reasoning_completed"
         with event_data="Turn {!@variables.turn_count} completed"
```

---

## Dynamic Action Routing (`available when`)

Filter which actions the LLM can see based on context.

```
actions:
   assign_ticket: @actions.assign_ticket
      available when @variables.ticket_status == "new"
      with ticket_id=@variables.ticket_id
      with name=...

   update_status: @actions.update_status
      available when @variables.ticket_status == "assigned" or @variables.ticket_status == "in_progress"
      with ticket_id=@variables.ticket_id
      with new_status=...

   close_ticket: @actions.close_ticket
      available when @variables.ticket_status == "resolved"
      with ticket_id=@variables.ticket_id

   escalate_ticket: @actions.escalate_ticket
      available when @variables.ticket_priority == "high" or @variables.ticket_priority == "urgent"
      with ticket_id=@variables.ticket_id
      with reason=...

   delete_ticket: @actions.delete_ticket
      available when @variables.user_role == "admin"
      with ticket_id=@variables.ticket_id
```
