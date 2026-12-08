# Reproducibility

Pin the package and R versions, registry commit, prompt version, provider model, generation settings, article files, and reference table. Keep generated audit directories with the analysis record and record provider model changes. Preserve the execution report and summary so observed elapsed time and provider-reported token counts can be compared across reruns. Token availability depends on the provider response; do not treat missing usage metadata as zero consumption.

For a new study, run a small reviewed subset in reference mode, inspect evidence and disagreements, then scale up. Prompt changes require a new version and comparison against the same reviewed fixtures.
