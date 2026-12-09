# Providers and models

Provider and model are explicit arguments. `available_provider_models()` is a discovery helper, not a frozen catalogue; hosted lists change and may require credentials. Reliability controls include `timeout`, `max_retries`, `retry_wait_seconds`, `retry_backoff`, and `rate_limit_seconds`.

Claude Haiku 5.5 rejects sampling parameters: its adapter omits `temperature`, `top_p` and `top_k`. For a structured scale, it sends the registered response schema via `output_config.format`; the package still validates the returned output. No Claude reasoning effort is sent by this adapter; the provider's default applies. The Claude adapter currently sets `max_tokens` to 8192. Provider-specific options can differ even when workflow arguments share names.

The optional `chatgpt_plan` adapter uses local OAuth and is distinct from the OpenAI API provider. Record the selected model and settings in the audit output.

`run_llm()` preserves its plain character return by default. Set `return_metadata = TRUE` to attach `scaleLLMflow_usage` and `scaleLLMflow_elapsed_seconds` attributes. Usage fields are normalized to input, output, total, cached-input, and reasoning tokens when the provider returns them. Unsupported fields are `NA`; this is not evidence of zero token use. Elapsed time includes retries and configured rate-limit waits.
