usage_value <- function(x, path) {
  for (key in path) {
    if (!is.list(x) || is.null(x[[key]])) return(NA_real_)
    x <- x[[key]]
  }
  value <- suppressWarnings(as.numeric(unlist(x, use.names = FALSE)[1]))
  if (!length(value) || !is.finite(value)) NA_real_ else value
}

first_usage_value <- function(x, paths) {
  for (path in paths) {
    value <- usage_value(x, path)
    if (!is.na(value)) return(value)
  }
  NA_real_
}

normalize_provider_usage <- function(usage = NULL, provider = NA_character_) {
  provider <- provider_alias(provider %||% "")
  usage <- usage %||% list()
  input <- first_usage_value(usage, list(
    c("input_tokens"), c("prompt_tokens"), c("promptTokenCount"), c("inputTokenCount")
  ))
  output <- first_usage_value(usage, list(
    c("output_tokens"), c("completion_tokens"), c("candidatesTokenCount"), c("outputTokenCount")
  ))
  total <- first_usage_value(usage, list(c("total_tokens"), c("totalTokenCount")))
  if (is.na(total) && !is.na(input) && !is.na(output)) total <- input + output
  cached <- first_usage_value(usage, list(
    c("cached_input_tokens"), c("cachedContentTokenCount"),
    c("input_tokens_details", "cached_tokens"), c("cache_read_input_tokens")
  ))
  reasoning <- first_usage_value(usage, list(
    c("reasoning_tokens"), c("thoughtsTokenCount"),
    c("output_tokens_details", "reasoning_tokens")
  ))
  provider_elapsed <- first_usage_value(usage, list(c("total_duration")))
  if (!is.na(provider_elapsed)) provider_elapsed <- provider_elapsed / 1e9
  list(
    provider = provider,
    input_tokens = input,
    output_tokens = output,
    total_tokens = total,
    cached_input_tokens = cached,
    reasoning_tokens = reasoning,
    provider_elapsed_seconds = provider_elapsed
  )
}

attach_llm_usage <- function(text, usage = NULL, provider = NA_character_) {
  text <- as.character(text)
  attr(text, "scaleLLMflow_usage") <- normalize_provider_usage(usage, provider)
  text
}

llm_usage <- function(text) {
  attr(text, "scaleLLMflow_usage", exact = TRUE) %||%
    normalize_provider_usage(NULL, NA_character_)
}

attach_execution_time <- function(operation) {
  started <- proc.time()[["elapsed"]]
  result <- operation()
  attr(result, "scaleLLMflow_elapsed_seconds") <- unname(proc.time()[["elapsed"]] - started)
  result
}

llm_elapsed_seconds <- function(text) {
  value <- attr(text, "scaleLLMflow_elapsed_seconds", exact = TRUE)
  if (is.null(value)) NA_real_ else as.numeric(value)
}

sum_known_metrics <- function(values, field) {
  x <- vapply(values, function(item) {
    value <- item[[field]]
    if (is.null(value) || !length(value)) NA_real_ else as.numeric(value[[1]])
  }, numeric(1))
  if (!length(x) || all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
}

aggregate_llm_usage <- function(calls = list()) {
  metrics <- lapply(calls, function(call) call$usage %||% call)
  list(
    calls = length(calls),
    elapsed_seconds = sum_known_metrics(calls, "elapsed_seconds"),
    input_tokens = sum_known_metrics(metrics, "input_tokens"),
    output_tokens = sum_known_metrics(metrics, "output_tokens"),
    total_tokens = sum_known_metrics(metrics, "total_tokens"),
    cached_input_tokens = sum_known_metrics(metrics, "cached_input_tokens"),
    reasoning_tokens = sum_known_metrics(metrics, "reasoning_tokens")
  )
}

llm_call_metrics <- function(text) {
  list(
    usage = llm_usage(text),
    elapsed_seconds = llm_elapsed_seconds(text)
  )
}
