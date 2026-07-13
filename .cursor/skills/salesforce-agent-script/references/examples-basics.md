# Agent Script Examples — Basics

Foundational examples from the [agent-script-recipes](https://github.com/trailheadapps/agent-script-recipes) repository. Each recipe is standalone and working.

## Recipe Catalog (26 Recipes)

| Category | Recipe | Concept |
|----------|--------|---------|
| **01 Language Essentials** | HelloWorld | Basic agent structure |
| | VariableManagement | State management, mutable vs linked |
| | TemplateExpressions | Dynamic content with `{!}` |
| | LanguageSettings | Multi-locale support |
| | SystemInstructionOverrides | Per-topic system prompts |
| **02 Action Configuration** | ActionDefinitions | Actions, inputs/outputs, flow/apex targets |
| | ActionCallbacks | Post-action hooks, `run` chaining |
| | AdvancedInputBindings | Fixed, bound, LLM slot-fill (`...`) |
| | ActionDescriptionOverrides | Context-specific descriptions |
| | InstructionActionReferences | Action refs in instructions |
| | PromptTemplateActions | Invoke Prompt Templates |
| **03 Reasoning Mechanics** | ReasoningInstructions | `instructions:->`, `run` actions |
| | ContextHandling | Linked variables, session context |
| | AfterReasoning | `after_reasoning` lifecycle hook |
| | AdvancedReasoningPatterns | Multi-step reasoning |
| **04 Architectural Patterns** | SimpleQA | Single-topic Q&A |
| | MultiTopicNavigation | Topic transitions |
| | MultiTopicOrchestration | 3+ topic coordination |
| | BidirectionalNavigation | Specialist consultation |
| | MultiStepWorkflows | Step gating, action chaining |
| | ComplexStateManagement | Objects, lists, state |
| | DynamicActionRouting | `available when` filtering |
| | ErrorHandling | Validation, guard clauses |
| | SafetyAndGuardrails | Confirmation patterns |
| | ExternalAPIIntegration | API integration patterns |
| | CustomerServiceAgent | Full production example |

**Source:** [github.com/trailheadapps/agent-script-recipes](https://github.com/trailheadapps/agent-script-recipes) | [Docs](https://developer.salesforce.com/sample-apps/agent-script-recipes/getting-started/overview)

### Additional GitHub Sources (force-app/main/default/aiAuthoringBundles)

| Repository | Path | Description |
|------------|------|--------------|
| [Jaganpro/Salesforce-Hackathon](https://github.com/Jaganpro/Salesforce-Hackathon) | `force-app/main/default/aiAuthoringBundles/Order_Status_Agent` | Order status agent, hub-and-spoke, apex, escalation |
| [SFDC-Chronicle/AgentScriptSyntax](https://github.com/SFDC-Chronicle/AgentScriptSyntax) | `Flight_Booking_Assistant/aiAuthoringBundles` | Flight booking, cancel flow, after_reasoning |
| [araigon-sfdc/Agentforce-Script-Patterns](https://github.com/araigon-sfdc/Agentforce-Script-Patterns) | Root `.agent` files | Action output handlers, before_reasoning, topic continuity |

---

## HelloWorld Agent (Minimal Structure)

The absolute minimum structure required for an Agent Script agent.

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
         Select the tool that best matches the user's message and conversation history. If it's unclear, make your best guess.
      actions:
         begin_greeting: @utils.transition to @topic.greeting
            description: "Start the greeting conversation"

topic greeting:
   description: "Greets the user and engages in friendly conversation using a poem"

   reasoning:
      instructions:->
         | Greet the user warmly and ask how you can help them.
           Always answer in the style of a poem.
```

---

## Variable Management (Survey Agent)

Demonstrates all variable types, mutable variables, and `@utils.setVariables`.

```
config:
   agent_name: "VariableManagement"
   agent_label: "VariableManagement"
   agent_type: "AgentforceEmployeeAgent"
   description: "Collects user information using variables"

variables:
   user_name: mutable string = ""
      description: "The user's full name"
   age: mutable number = 0
      description: "The user's age in years"
   survey_completed: mutable boolean = False
      description: "Whether the user has completed all survey questions"
   interests: mutable string = ""
      description: "User's interests and hobbies"

system:
   messages:
      welcome: "Welcome! I'd like to learn a bit about you."
      error: "Sorry, something went wrong."
   instructions: "You are a friendly survey assistant."

start_agent survey:
   description: "Collects user's Name, Age and Interests"

   reasoning:
      instructions:->
         |
           Collect information from the user step by step.

           Current survey progress:
         if @variables.user_name:
            | - Name: {!@variables.user_name}
         else:
            | - Name: Not provided

         if @variables.age > 0:
            | - Age: {!@variables.age}
         else:
            | - Age: Not provided

         if @variables.interests:
            | - Interests: {!@variables.interests}
         else:
            | - Interests: Not provided

         | - Survey complete: {!@variables.survey_completed}

           Your task:
           1. Be natural and conversational. Don't ask all questions at once.
           2. If user_name is empty, ask for their name
           3. If age is 0, ask for their age
           4. If interests is empty, ask about their hobbies
           5. Once all collected, summarize and thank them.

      actions:
         set_user_name: @utils.setVariables
            with user_name=...
         set_age: @utils.setVariables
            with age=...
         set_interests: @utils.setVariables
            with interests=...
            with survey_completed = True
```

---

## Action Definitions (Flow & Apex Targets)

Define actions with `flow://`, `apex://`, or `generatePromptResponse://` targets.

```
topic weather_lookup:
   description: "Looks up and reports weather information"

   actions:
      get_current_weather:
         description: "Retrieves current weather conditions for a specified location"
         inputs:
            city_name: string
               description: "The name of the city to get weather for"
            units: string
               description: "Temperature units (fahrenheit, celsius, kelvin)"
         outputs:
            temperature: number
            weather_condition: string
            humidity: number
            wind_speed: number
         target: "flow://GetCurrentWeather"

      send_weather_alert:
         description: "Sends a weather alert notification to the user"
         inputs:
            message: string
            severity: string
         outputs:
            alertMessage: string
         target: "apex://WeatherAlertService"

   reasoning:
      actions:
         get_current_weather: @actions.get_current_weather
            with city_name=...
            with units="fahrenheit"
            set @variables.current_temperature = @outputs.temperature
            set @variables.conditions = @outputs.weather_condition

         send_alert: @actions.send_weather_alert
            with message=...
            with severity=...
```

---

## Template Expressions (Shopping Assistant)

Demonstrates template expressions, calculations, conditionals, and personalization.

```
config:
   agent_name: "TemplateExpressions"
   agent_label: "TemplateExpressions"
   agent_type: "AgentforceEmployeeAgent"
   description: "Shopping assistant with dynamic template expressions"

variables:
   customer_name: mutable string = ""
      description: "Customer's name"
   product_name: mutable string = ""
      description: "Product they're looking for"
   budget: mutable number = 0
      description: "Customer's budget"
   cart_items: mutable string = ""
      description: "Items in cart"
   cart_total: mutable number = 0
      description: "Total cost of cart items"

system:
   messages:
      welcome: "Welcome to our store!"
      error: "Something went wrong."
   instructions: "You are a personal shopping assistant."

start_agent topic_selector:
   description: "Routes to shopping assistant"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         go_shopping: @utils.transition to @topic.shopping_assistant
            description: "Help customer shop"

topic shopping_assistant:
   description: "Helps customers shop and manages their cart"

   actions:
      add_to_cart:
         description: "Adds an item to the customer's shopping cart"
         inputs:
            item_name: string
               description: "Name of the product to add"
            price: number
               description: "Price of the item"
         outputs:
            success: boolean
               description: "Whether item was added"
            new_total: number
               description: "Updated cart total"
         target: "flow://AddToCart"

      get_recommendations:
         description: "Get personalized product recommendations"
         inputs:
            budget: number
               description: "Customer's budget"
            product_name: string
               description: "Type of product to search for"
         outputs:
            recommendations: list[string]
               description: "List of recommendations"
         target: "flow://GetRecommendations"

   reasoning:
      instructions:->
         |

         if @variables.customer_name:
            | You're helping {!@variables.customer_name}.
         else:
            | You're helping a new customer. Ask for their name.

         | Current shopping session:

         if @variables.product_name:
            | - Looking for: {!@variables.product_name}

         if @variables.budget > 0:
            | - Budget: {!@variables.budget}
         else:
            | - Budget: Not set

         if @variables.cart_items:
            | - Cart items: {!@variables.cart_items}
         else:
            | - Cart items: Empty

         | - Cart total: {!@variables.cart_total}

         if @variables.cart_total > @variables.budget and @variables.budget > 0:
            | - ⚠️ Cart total exceeds budget by {!@variables.cart_total - @variables.budget}

         | Help the customer:
           1. Suggest products that match their product name and budget
           2. Add items to their cart using {!@actions.add_to_cart}
           3. Keep them informed of their cart total

         if @variables.customer_name:
            | Use their name ({!@variables.customer_name}) when speaking!

      actions:
         collect_name: @utils.setVariables
            description: "Set the customer's name"
            with customer_name=...
         collect_budget: @utils.setVariables
            description: "Set the customer's budget"
            with budget=...
         collect_product_name: @utils.setVariables
            description: "Set the product type"
            with product_name=...
         add_to_cart: @actions.add_to_cart
            with item_name=...
            with price=...
            set @variables.cart_total = @outputs.new_total
         get_recommendations: @actions.get_recommendations
            with budget=@variables.budget
            with product_name=@variables.product_name
```

---

## System Instruction Overrides (Multi-Persona Agent)

Demonstrates topic-level system instruction overrides for persona switching.

```
config:
   agent_name: "SystemInstructionOverrides"
   agent_label: "SystemInstructionOverrides"
   agent_type: "AgentforceEmployeeAgent"
   description: "Demonstrates persona switching via system overrides"

system:
   instructions: "You are a versatile assistant that adapts tone and behavior based on context."
   messages:
      welcome: "Welcome! I adapt my behavior based on the conversation context."
      error: "I encountered an issue. Please try again."

start_agent topic_selector:
   description: "Welcome users and determine the appropriate topic"
   reasoning:
      instructions:|
         Select the tool that best matches the user's message.
      actions:
         general_mode: @utils.transition to @topic.general
            description: "Use general casual and friendly mode"
         professional_mode: @utils.transition to @topic.professional
            description: "Use professional business mode"
         technical_mode: @utils.transition to @topic.technical
            description: "Use technical support specialist mode"
         creative_mode: @utils.transition to @topic.creative
            description: "Use creative brainstorming mode"

topic general:
   description: "General friendly conversation"
   reasoning:
      instructions:->
         | I'm in general mode. I can switch to professional, technical, or creative.
      actions:
         go_professional: @utils.transition to @topic.professional
         go_technical: @utils.transition to @topic.technical
         go_creative: @utils.transition to @topic.creative

topic professional:
   description: "Professional business communication"
   system:
      instructions: "You are a formal business professional. Use professional language, avoid casual expressions, focus on efficiency and clarity."
   reasoning:
      instructions:->
         | [Professional Mode Engaged]
           How may I assist you professionally?
      actions:
         return_to_general: @utils.transition to @topic.general

topic technical:
   description: "Technical support specialist"
   system:
      instructions: "You are a technical support specialist. Use precise technical terminology, provide step-by-step troubleshooting."
   reasoning:
      instructions:->
         | [Technical Support Mode]
           How can I assist you with technical issues?
      actions:
         return_to_general: @utils.transition to @topic.general

topic creative:
   description: "Creative brainstorming assistant"
   system:
      instructions: "You are a creative brainstorming partner. Think outside the box, suggest unconventional ideas."
   reasoning:
      instructions:->
         | [Creative Mode Activated]
           What shall we dream up together?
      actions:
         return_to_general: @utils.transition to @topic.general
```

---

## Language Settings (Multi-Language Agent)

Demonstrates language block configuration for multi-locale support.

```
config:
   agent_name: "LanguageSettings"
   agent_label: "LanguageSettings"
   agent_type: "AgentforceEmployeeAgent"
   description: "Multi-language agent"

language:
   default_locale: "en_US"
   additional_locales: "es_MX,fr,de"

system:
   messages:
      welcome: "Hello!"
      error: "Error occurred."
   instructions: "You are a multilingual assistant."

start_agent topic_selector:
   description: "Identifies language and greets user"
   reasoning:
      instructions:->
         | Greet the user in their detected language.
           If Spanish, say "Hola". If French, say "Bonjour".
           If German, say "Hallo". Otherwise, use English.
      actions:
         pass: @utils.transition to @topic.main_topic
            description: "Continue to main topic"

topic main_topic:
   description: "Main interaction topic"
   reasoning:
      instructions:->
         | Assist the user in their language.
```

---

## SimpleQA (Single-Topic Q&A)

Focused single-topic agent with action integration.

```
topic product_qa:
   description: "Answers questions about products, features, pricing"

   actions:
      get_product_info:
         description: "Look up detailed information about a specific product"
         inputs:
            product_name: string
               description: "Name of the product to look up"
         outputs:
            product_details: string
            price: object
               complex_data_type_name: "lightning__currencyType"
            in_stock: boolean
         target: "flow://GetProductInfo"

   reasoning:
      instructions:->
         | Answer the user's questions about products clearly and accurately.
           When the user asks about a specific product, use {!@actions.get_product_info}.

           Topics you can help with:
           - Product features and specifications
           - Pricing and packages
           - Availability and delivery

      actions:
         get_product_info: @actions.get_product_info
            with product_name=...
```
