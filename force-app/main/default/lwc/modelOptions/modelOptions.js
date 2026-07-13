/**
 * Shared module for LLM model options.
 * Import getModelOptions directly from @salesforce/apex/AftcController.getModelOptions in LWCs
 * (wire adapters cannot be re-exported). This module exports the default constant only.
 */

/** Default model API name when no selection is made (matches Apex fallback) */
export const DEFAULT_MODEL = 'sfdc_ai__DefaultOpenAIGPT4OmniMini';
