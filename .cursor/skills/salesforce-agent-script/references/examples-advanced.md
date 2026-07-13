# Agent Script Examples — Advanced

Advanced patterns, production examples, and community contributions.

---

## Prompt Template Actions

Demonstrates invoking Salesforce Prompt Templates from Agent Script.

```
config:
   agent_name: "PromptTemplateActions"
   agent_label: "PromptTemplateActions"
   agent_type: "AgentforceEmployeeAgent"
   description: "Generates personalized schedules using Prompt Templates"

system:
   instructions: "You are an assistant that uses Prompt Templates to generate personalized schedules."
   messages:
      welcome: "Hi! I can generate personalized schedules using Prompt Templates."
      error: "Something went wrong."

start_agent topic_selector:
   description: "Welcome users and begin scheduling"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         generate_schedule: @utils.transition to @topic.schedule_generation
            description: "Route here for any scheduling request"

topic schedule_generation:
   description: "Generates a personalized schedule"

   actions:
      generate_personalized_schedule:
         description: "Generate a personalized schedule with a prompt template."
         inputs:
            "Input:email": string
               description: "User's email address"
               is_required: True
         outputs:
            promptResponse: string
               description: "The generated schedule."
               is_used_by_planner: True
               is_displayable: True
         target: "generatePromptResponse://Generate_Personalized_Schedule"

   reasoning:
      instructions:->
         | 1. Ask for their email address
           2. When you have the email, run {!@actions.generate_personalized_schedule}
           3. Output the personalized schedule
           Never ask about goals, preferences, or interests.
      actions:
         generate_personalized_schedule: @actions.generate_personalized_schedule
            with "Input:email" = ...
```

---

## Instruction Action References (Guide LLM Tool Selection)

Embed `{!@actions.action_name}` in instructions to guide the LLM when to call tools.

```
topic case_management:
   description: "Manages support cases"
   actions:
      create_case:
         description: "Creates a support case"
         inputs:
            subject: string
               description: "Subject of the case"
         outputs:
            case_number: string
               description: "The created case number"
         target: "flow://CreateCase"

   reasoning:
      instructions:->
         | If the user has an issue that requires support, help them.

         if @variables.next_open_time:
            | We are OUTSIDE business hours. Support opens at {!@variables.next_open_time}.
              Create a support case using {!@actions.create_case} and share the Case Number.
         else:
            | We are WITHIN business hours. Help the user resolve their issue directly.

      actions:
         create_case: @actions.create_case
            with subject=...
```

---

## Context Handling (Linked Variables)

Use `linked` variables with `source:` to read from session/context. **Cannot be modified** by the agent.

```
variables:
   session_id: linked string
      description: "Unique session identifier"
      source: @session.sessionID

   user_id: linked string
      description: "Authenticated user ID"
      source: @context.userId

   channel_type: linked string
      description: "Communication channel (web, mobile, sms)"
      source: @context.channelType

   user_name: mutable string = ""
      description: "User's display name (fetched using user_id)"
```

In reasoning, use linked variables for personalization:

```
reasoning:
   instructions:->
      | Session ID: {!@variables.session_id}
      if @variables.user_name:
         | User: {!@variables.user_name}
      else:
         | User: {!@variables.user_id}
      | Channel: {!@variables.channel_type}
```

---

## Action Description Overrides (Context-Aware Descriptions)

Override action descriptions per topic for better LLM tool selection based on user expertise.

```
topic beginner_mode:
   description: "Simplified interface for beginners"
   actions:
      perform_search:
         description: "Search the knowledge base"
         inputs:
            query: string
            filters: string
         outputs:
            results: list[object]
         target: "flow://PerformSearch"
   reasoning:
      instructions:->
         | Beginner Mode - I'll help with basic tasks using simple language.
      actions:
         simple_search: @actions.perform_search
            with query=...
            with filters=...

topic advanced_mode:
   description: "Full technical interface"
   actions:
      perform_search:
         description: "Execute knowledge base query with advanced filters (type, date range, tags). Returns paginated results with relevance scoring."
         inputs:
            query: string
            filters: string
         outputs:
            results: list[object]
         target: "flow://PerformSearch"
   reasoning:
      instructions:->
         | Advanced Mode - All features with detailed technical descriptions.
      actions:
         advanced_search: @actions.perform_search
            with query=...
            with filters=...
```

---

## Reasoning Instructions (Order Status)

Demonstrates procedural instructions with conditional branches and data fetching.

```
config:
   agent_name: "ReasoningInstructions"
   agent_label: "ReasoningInstructions"
   agent_type: "AgentforceEmployeeAgent"
   description: "Dynamic order status with procedural instructions"

variables:
   order_id: mutable string = ""
      description: "Order ID to look up"
   order_status: mutable string = ""
      description: "Current order status"
   order_details: mutable string = ""
      description: "Detailed order information"
   tracking_number: mutable string = ""
      description: "Shipping tracking number"

system:
   messages:
      welcome: "I can help you check your order status."
      error: "Something went wrong."
   instructions: "You are an order status assistant."

start_agent topic_selector:
   description: "Routes to order status"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         go_order: @utils.transition to @topic.order_status
            description: "Check order status"

topic order_status:
   description: "Looks up and explains order status"

   actions:
      get_order_status:
         description: "Retrieves current status for an order"
         inputs:
            order_id: string
               description: "Order ID to check"
         outputs:
            status: string
               description: "Current status (pending, shipped, delivered, cancelled)"
            details: object
               description: "Detailed order information"
               complex_data_type_name: "lightning__recordInfoType"
            tracking_number: string
               description: "Tracking number if shipped"
         target: "flow://GetOrderStatus"

   reasoning:
      instructions:->
         if not @variables.order_id:
            | Ask for the order number.

         if @variables.order_id and not @variables.order_status:
            run @actions.get_order_status
               with order_id=@variables.order_id
               set @variables.order_status = @outputs.status
               set @variables.order_details = @outputs.details
               set @variables.tracking_number = @outputs.tracking_number

         if @variables.order_status:
            | Order {!@variables.order_id} status: {!@variables.order_status}

         if @variables.order_id and not @variables.order_status:
            | No order found for {!@variables.order_id}. Ask to verify.

         if @variables.order_status == "pending":
            | Order is being processed. Tracking info within 24 hours.

         if @variables.order_status == "shipped":
            | Order shipped! Tracking: {!@variables.tracking_number}

         if @variables.order_status == "delivered":
            | Order delivered. Confirm receipt. Offer help with returns.

         if @variables.order_status == "cancelled":
            | Order cancelled. Check refund. Offer new order.

         | Be proactive and helpful.

      actions:
         get_order_status: @actions.get_order_status
            with order_id=...
            set @variables.order_status = @outputs.status
            set @variables.order_details = @outputs.details
            set @variables.tracking_number = @outputs.tracking_number
```

---

## Advanced Input Bindings (Report Generator)

Demonstrates all three input binding patterns: LLM slot-filling, fixed values, and variable binding.

```
config:
   agent_name: "AdvancedInputBindings"
   agent_label: "AdvancedInputBindings"
   agent_type: "AgentforceEmployeeAgent"
   description: "Report generation with all input binding patterns"

variables:
   report_type: mutable string = ""
      description: "Type of report"
   start_date: mutable string = ""
      description: "Report start date"
   end_date: mutable string = ""
      description: "Report end date"
   user_id: mutable string = "USER123"
      description: "Current user ID"
   include_charts: mutable boolean = True
      description: "Whether to include charts"
   format: mutable string = "pdf"
      description: "Output format"

system:
   messages:
      welcome: "I can generate reports for you."
      error: "Report generation error."
   instructions: "You are a report generation assistant."

start_agent topic_selector:
   description: "Routes to report generation"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         go_report: @utils.transition to @topic.report_generation
            description: "Generate a report"

topic report_generation:
   description: "Generates reports with various input binding patterns"

   actions:
      generate_report:
         description: "Generates a custom report"
         inputs:
            report_type: string
               description: "Type of report (sales, analytics, performance)"
            start_date: object
               description: "Start date (YYYY-MM-DD)"
               complex_data_type_name: "lightning__dateType"
            end_date: object
               description: "End date (YYYY-MM-DD)"
               complex_data_type_name: "lightning__dateType"
            user_id: string
               description: "User ID for access control"
            format: string
               description: "Output format (pdf, csv, excel, html)"
            include_charts: boolean
               description: "Whether to include charts"
            options: string
               description: "Additional report options"
         outputs:
            report_url: string
               description: "URL to download report"
            success: boolean
               description: "Whether report was generated"
         target: "flow://GenerateReport"

   reasoning:
      instructions:->
         | Help user specify report type, date range, and format.
      actions:
         # Pattern 1: LLM slot-filling with fixed defaults
         create_simple_report: @actions.generate_report
            description: "Generate a new report with user-provided details."
            with report_type=...
            with start_date=...
            with end_date=...
            with user_id=@variables.user_id
            with format="pdf"
            with include_charts=True
            with options=...

         # Pattern 2: All from variables
         create_custom_report: @actions.generate_report
            description: "Generate report using stored settings."
            available when @variables.report_type != ""
            with report_type=@variables.report_type
            with start_date=@variables.start_date
            with end_date=@variables.end_date
            with user_id=@variables.user_id
            with format=@variables.format
            with include_charts=@variables.include_charts
            with options=...

         # Pattern 3: Mixed binding
         create_mixed_report: @actions.generate_report
            description: "Generate new report type reusing stored dates."
            available when @variables.start_date != ""
            with report_type=...
            with start_date=@variables.start_date
            with end_date=@variables.end_date
            with user_id=@variables.user_id
            with format="pdf"
            with include_charts=True
            with options=...
```

---

## Customer Service Agent (Complete Example)

Full agent with identity verification, order management, and escalation.

```
config:
   agent_name: "Customer_Service_Bot"
   agent_label: "Customer Service Bot"
   description: "Full customer service agent with verification"

system:
   instructions: "You are a helpful customer service assistant."
   messages:
      welcome: "Welcome! How can I help you today?"
      error: "Sorry, something went wrong. Please try again."

variables:
   member_email: mutable string = ""
      description: "Customer's email address"
   member_number: mutable string = ""
      description: "Customer's member number"
   member_name: mutable string = ""
      description: "Customer's name"
   verified: mutable boolean = False
      description: "Whether the user is verified"
   verification_code: mutable string = ""
      description: "Verification code sent to user"
   order_summary: mutable string = ""
      description: "Current order summary"
   order_id: mutable string = ""
      description: "Current order ID"
   num_turns: mutable number = 0
      description: "Number of conversation turns"

start_agent topic_selector:
   description: "Routes users to the appropriate topic."
   reasoning:
      instructions:->
         if @variables.verified == False:
            transition to @topic.Identity
         | Select the best tool based on conversation history.
      actions:
         go_to_order: @utils.transition to @topic.Order_Management
            description: "Handles order lookup, refunds."
            available when @variables.verified == True

topic Identity:
   description: "Handles verification of the user's identity."
   reasoning:
      instructions:->
         if @variables.member_email != "":
            run @actions.send_verification_code
               with email=@variables.member_email
               with member_number = @variables.member_number
               set @variables.verification_code=@outputs.verification_code
               set @variables.member_name=@outputs.member_name
         | Greet the user and verify their identity.
           Ask for the verification code and use {!@actions.validate_verification_code}.
      actions:
         send_verification_code: @actions.send_verification_code
            with email=@variables.member_email
            with member_number=@variables.member_number
            set @variables.verification_code=@outputs.verification_code
         validate_verification_code: @actions.validate_verification_code
            available when @variables.verification_code != None
            with user_verification_code=...
            set @variables.verified=@outputs.verification
         go_to_order_management: @utils.transition to @topic.Order_Management
            available when @variables.verified == True

   actions:
      send_verification_code:
         description: "Send a verification code to the member."
         inputs:
            email: string
            member_number: string
         outputs:
            verification_code: string
            member_name: string
         target: "flow://Get_Verification_Code"

      validate_verification_code:
         description: "Validate the verification code."
         inputs:
            user_verification_code: string
         outputs:
            verification: boolean
         target: "flow://validate_Verification_Code"

topic Order_Management:
   description: "Handles order lookup, updates, and summaries."
   reasoning:
      instructions:->
         set @variables.num_turns = @variables.num_turns + 1
         if @variables.order_summary == "":
            run @actions.lookup_current_order
               with member_email=@variables.member_email
               set @variables.order_summary=@outputs.order_summary
         | Welcome {!@variables.member_name}.
           Current order: {!@variables.order_summary}.
           For past orders, ask for Order ID and use {!@actions.lookup_order}.
      actions:
         lookup_order: @actions.lookup_order
            with query = ...
            set @variables.order_summary=@outputs.order_summary
            set @variables.order_id=@outputs.order_id

   after_reasoning:
      if @variables.num_turns > 5:
         transition to @topic.escalate_order

   actions:
      lookup_order:
         description: "Retrieve order details."
         inputs:
            query: string
         outputs:
            order_summary: string
            order_id: string
         target: "flow://Get_Order_Details"
      lookup_current_order:
         description: "Retrieve current order details."
         inputs:
            member_email: string
         outputs:
            order_summary: string
            order_id: string
         target: "flow://Get_Current_Order"
```

---

## Order Status Agent (Hub-and-Spoke, Community)

From [Jaganpro/Salesforce-Hackathon](https://github.com/Jaganpro/Salesforce-Hackathon). Hub topic routes to spoke topics; uses `apex://` target and `@utils.escalate`.

```
config:
   developer_name: "Order_Status_Agent"
   agent_type: "AgentforceServiceAgent"
   default_agent_user: "test_agent@org.ext"

start_agent greeting:
   description: "Welcome and route to appropriate topic"
   reasoning:
      instructions: |
         Welcome the customer. Route by intent:
         - Order status → order_lookup
         - Help/FAQ → order_help
         - Goodbye → farewell
      actions:
         check_order: @utils.transition to @topic.order_lookup
         get_help: @utils.transition to @topic.order_help
         say_goodbye: @utils.transition to @topic.farewell

topic order_lookup:
   description: "Look up order by order number"
   actions:
      check_order_status:
         description: "Look up order from Order_Tracking__c"
         inputs:
            order_number: string
         outputs:
            order_found: boolean
            order_status: string
            tracking_number: string
         target: "apex://OrderStatusService"
   reasoning:
      actions:
         lookup_order: @actions.check_order_status
            with order_number = ...
            set @variables.order_found = @outputs.order_found
            set @variables.order_status = @outputs.order_status
            set @variables.lookup_attempted = True

         clear_and_search_again: @utils.setVariables
            available when @variables.order_found == True
            with order_found = False
            with lookup_attempted = False

topic order_help:
   description: "FAQ and escalation"
   reasoning:
      actions:
         escalate_now: @utils.escalate
            description: "Transfer to human agent"
```

---

## Action Output Handler (Result Handler Topic, Community)

From [araigon-sfdc/Agentforce-Script-Patterns](https://github.com/araigon-sfdc/Agentforce-Script-Patterns). Use a **dedicated result handler topic** instead of handling output in the same topic.

```
start_agent Topic_Selector:
   before_reasoning:
      if @variables.order_details_lookup_looking_up_order:
         transition to @topic.Order_Details_Lookup

topic Order_Details_Lookup:
   before_reasoning:
      set @variables.order_details_lookup_looking_up_order = True

   reasoning:
      instructions:->
         | Ask for email, order number, billing last name.
           Call {!@actions.get_order_info_by_order_number}.
      actions:
         get_order_info_by_order_number: @actions.get_order_info_by_order_number
            with input_billingLastName = ...
            with input_Email = ...
            with input_orderNumber = ...
            set @variables.order_details_lookup_order_details_info = @outputs.output_orderDetailsInfo
            transition to @topic.Order_Details_Lookup_Result_Handler

topic Order_Details_Lookup_Result_Handler:
   description: "Handles result of order details lookup"
   reasoning:
      instructions:->
         if @variables.order_details_lookup_order_details_info is not None:
            set @variables.order_details_lookup_looking_up_order = False
            | Provide these order details: {!@variables.order_details_lookup_order_details_info}
         if @variables.order_details_lookup_order_details_info is None and @variables.order_details_lookup_order_lookup_attempt_number == 1:
            | Request customer to double-check and provide correct details.
```

---

## Flight Booking (after_reasoning, Topic as Tool, Community)

From [SFDC-Chronicle/AgentScriptSyntax](https://github.com/SFDC-Chronicle/AgentScriptSyntax). Uses `after_reasoning` to process action outputs, and exposes a topic as a tool via `@topic.name`.

```
topic fetch_booking_details:
   reasoning:
      actions:
         get_booking_details: @actions.get_booking_details
            with bookingno = ...
            with emaildetails = ...
            set @variables.bookingid = @outputs.bookingid
            set @variables.bookingdetails = @outputs.bookingdetails

   after_reasoning:
      if @variables.bookingdetails != None and @variables.bookingdetails.data != None:
         set @variables.traveldate = @variables.bookingdetails.data.Travel_Start_Date__c
         set @variables.priortymember = @variables.bookingdetails.data.Priority_Member__c
      if @variables.iscalledfromcancel == True and @variables.bookingid != "":
         transition to @topic.cancel_booking

topic cancel_booking:
   reasoning:
      actions:
         tool_fetch_booking_details: @topic.fetch_booking_details
            description: "Fetch flight details by booking number or email"
```

---

## More Examples

| Resource | Description |
|----------|-------------|
| [agent-script-recipes](https://github.com/trailheadapps/agent-script-recipes) | 26 working recipes with `.agent` files, READMEs, and deployment metadata |
| [Recipe docs](https://developer.salesforce.com/sample-apps/agent-script-recipes/getting-started/overview) | Learning paths, recipe catalog, quick reference |
| [Agent Script docs](https://developer.salesforce.com/docs/ai/agentforce/guide/agent-script.html) | Official Agent Script reference |
