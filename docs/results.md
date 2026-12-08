# Results and auditability

Dataset runs write `prompt_used.md`, a consensus CSV, an evidence CSV, an execution report, an execution summary, one audit log per article, and an errors CSV only when failures occurred. Audit metadata includes package/R versions, provider/model, prompt source and version, generation settings, input sizes, run ID, validation status, elapsed time, provider-reported token usage when available, and SHA-256 hashes for article text, prompt, request, and response.

`<scale>_Execution_Report.csv` gives one row per processed document. It separates local/conversion time from model-scoring time and reports conversion and assessment token counts separately. `Conversion_Mode`, provider, and model identify whether conversion used a local/basic or LLM-assisted route. `<scale>_Execution_Summary.csv` reports whole-run elapsed time and sums known token counts. The CSVs use the package's semicolon-delimited, Excel-compatible format.

Elapsed time covers each operation including configured rate-limit waits and retries. Token fields are copied from provider response metadata when available. They remain unavailable when a provider or account bridge does not expose usage; the package does not infer token counts or monetary cost. For local Ollama runs, the report uses prompt/evaluation counts and provider-reported generation duration when returned.

Treat raw responses and evidence as review material. Preserve the exact registry, prompt, article version, provider model, and output directory needed to reproduce an analysis. Do not publish private article text or credentials.
