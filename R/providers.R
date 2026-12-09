provider_alias <- function(provider) {
  provider <- tolower(provider)
  if (provider %in% c("chatgpt_plan", "chatgpt-plan", "chatgpt_account")) {
    return("chatgpt_plan")
  }
  if (provider == "chatgpt") {
    return("openai")
  }
  if (provider %in% c("anthropic", "claude")) {
    return("claude")
  }
  if (provider %in% c("mistral")) {
    return("mistral")
  }
  if (provider %in% c("ollama", "local")) {
    return("ollama")
  }
  provider
}

chatgpt_plan_bridge_dir <- function() {
  configured <- Sys.getenv("SCALELLMFLOW_CHATGPT_DIR", unset = "")
  if (nzchar(configured)) return(normalizePath(configured, mustWork = FALSE))
  file.path(path.expand("~"), ".scaleLLMflow", "chatgpt-plan")
}

chatgpt_plan_packaged_file <- function(name) {
  packaged <- system.file("chatgpt_plan", name, package = "scaleLLMflow")
  if (nzchar(packaged)) return(normalizePath(packaged, mustWork = FALSE))
  candidates <- c(
    file.path("inst", "chatgpt_plan", name),
    file.path("scaleLLMflow", "inst", "chatgpt_plan", name)
  )
  hit <- candidates[file.exists(candidates)]
  if (length(hit)) normalizePath(hit[[1]], mustWork = FALSE) else ""
}

chatgpt_plan_runner_path <- function() {
  configured <- Sys.getenv("SCALELLMFLOW_CHATGPT_RUNNER", unset = "")
  if (nzchar(configured)) return(normalizePath(configured, mustWork = FALSE))
  cached <- file.path(chatgpt_plan_bridge_dir(), "runner.mjs")
  if (file.exists(cached)) return(normalizePath(cached, mustWork = FALSE))
  packaged <- chatgpt_plan_packaged_file("runner.mjs")
  packaged_node_modules <- file.path(dirname(packaged), "node_modules", "jose")
  if (nzchar(packaged) && dir.exists(packaged_node_modules)) return(packaged)
  stop("ChatGPT plan bridge is not installed. Run chatgpt_plan_install() first.", call. = FALSE)
}

#' Install the local ChatGPT plan bridge.
#'
#' @param timeout Maximum installation time in seconds.
#' @export
chatgpt_plan_install <- function(timeout = 300) {
  bridge <- chatgpt_plan_bridge_dir()
  dir.create(bridge, recursive = TRUE, showWarnings = FALSE)
  packaged_runner <- chatgpt_plan_packaged_file("runner.mjs")
  packaged_package <- chatgpt_plan_packaged_file("package.json")
  if (!file.exists(packaged_runner) || !file.exists(packaged_package)) {
    stop("ChatGPT plan bridge files are not available in this package.", call. = FALSE)
  }
  file.copy(packaged_runner, file.path(bridge, "runner.mjs"), overwrite = TRUE)
  file.copy(packaged_package, file.path(bridge, "package.json"), overwrite = TRUE)
  npm <- Sys.getenv("SCALELLMFLOW_NPM", unset = if (.Platform$OS.type == "windows") "npm.cmd" else "npm")
  old <- getwd(); on.exit(setwd(old), add = TRUE); setwd(bridge)
  output <- system2(npm, c("install", "--omit=dev"), stdout = TRUE, stderr = TRUE, timeout = timeout)
  invisible(list(directory = bridge, output = output))
}

chatgpt_plan_bridge_call <- function(command, payload = list(), timeout = 300) {
  node <- Sys.getenv("SCALELLMFLOW_NODE", unset = "node")
  runner <- chatgpt_plan_runner_path()
  if (!file.exists(runner)) stop("ChatGPT plan bridge not found: ", runner, call. = FALSE)
  input <- jsonlite::toJSON(payload, auto_unbox = TRUE, null = "null", digits = NA)
  input_path <- tempfile("scalellmflow-chatgpt-", fileext = ".json")
  writeLines(input, input_path, useBytes = TRUE)
  on.exit(unlink(input_path), add = TRUE)
  output <- tryCatch(
    system2(node, c(shQuote(runner), shQuote(command), shQuote(input_path)), stdout = TRUE, stderr = TRUE, timeout = timeout),
    error = function(e) stop("Could not start the ChatGPT plan bridge: ", conditionMessage(e), call. = FALSE)
  )
  output <- output[nzchar(trimws(output))]
  if (!length(output)) stop("ChatGPT plan bridge returned no response.", call. = FALSE)
  parsed <- tryCatch(jsonlite::fromJSON(utils::tail(output, 1), simplifyVector = FALSE),
    error = function(e) stop("Invalid response from ChatGPT plan bridge: ", paste(output, collapse = "\n"), call. = FALSE))
  if (isTRUE(parsed$error)) stop(as.character(parsed$message %||% "ChatGPT plan request failed."), call. = FALSE)
  parsed
}

#' Connect the local package to a ChatGPT account through OAuth.
#'
#' @param label Label for the local connection.
#' @export
chatgpt_plan_login <- function(label = "scaleLLMflow") {
  chatgpt_plan_bridge_call("login", list(label = label))
}

#' Disconnect the local ChatGPT plan connection.
#' @export
chatgpt_plan_logout <- function() chatgpt_plan_bridge_call("logout")

#' Return the local ChatGPT plan connection status.
#' @export
chatgpt_plan_status <- function() chatgpt_plan_bridge_call("status")

#' List models available to the connected ChatGPT plan.
#'
#' @param timeout Maximum request time in seconds.
#' @export
chatgpt_plan_models <- function(timeout = 60) {
  result <- chatgpt_plan_bridge_call("models", timeout = timeout)
  rows <- result$models %||% list()
  if (!length(rows)) return(data.frame(provider = character(), model = character(), display_name = character()))
  data.frame(
    provider = "chatgpt_plan",
    model = vapply(rows, function(x) as.character(x$slug %||% x$model %||% ""), character(1)),
    display_name = vapply(rows, function(x) as.character(x$name %||% x$display_name %||% x$slug %||% ""), character(1)),
    stringsAsFactors = FALSE
  )
}

get_required_env <- function(names) {
  values <- Sys.getenv(names, unset = "")
  hit <- values[nzchar(values)]
  if (length(hit) == 0) {
    stop("Missing API key. Set one of: ", paste(names, collapse = ", "), call. = FALSE)
  }

  hit[[1]]
}

resolve_gemini_project <- function(project_id = NULL) {
  if (is.null(project_id)) return("")
  as.character(project_id)
}

# Keep a process-local timestamp so sequential dataset runs do not burst the
# provider API. A value of zero disables the delay.
enforce_rate_limit <- function(rate_limit_seconds) {
  if (!is.numeric(rate_limit_seconds) || length(rate_limit_seconds) != 1 ||
      is.na(rate_limit_seconds) || rate_limit_seconds < 0) {
    stop("rate_limit_seconds must be a non-negative number.", call. = FALSE)
  }
  if (rate_limit_seconds == 0) return(invisible(NULL))
  last_call <- getOption("scaleLLMflow.last_call_time", default = NA_real_)
  if (!is.na(last_call)) {
    wait <- rate_limit_seconds - (as.numeric(Sys.time()) - last_call)
    if (wait > 0) Sys.sleep(wait)
  }
  options(scaleLLMflow.last_call_time = as.numeric(Sys.time()))
  invisible(NULL)
}

# Extract useful details from httr2 errors without exposing credentials.
format_provider_error <- function(error, provider, model, attempt) {
  response <- error$resp %||% error$response
  status <- NA_integer_
  body <- ""
  if (!is.null(response)) {
    status <- tryCatch(httr2::resp_status(response), error = function(e) NA_integer_)
    body <- tryCatch(httr2::resp_body_string(response), error = function(e) "")
  }
  if (nzchar(body)) body <- substr(gsub("\\s+", " ", body), 1, 500)
  message <- paste0("LLM request failed (provider=", provider, ", model=", model,
                    ", attempt=", attempt, ")")
  if (!is.na(status)) message <- paste0(message, "; HTTP status=", status)
  if (nzchar(body)) message <- paste0(message, "; response=", body)
  message <- paste0(message, "; error=", conditionMessage(error))
  structure(list(message = message, provider = provider, model = model,
                 attempt = attempt, status = status, response_body = body,
                 parent = error), class = c("scaleLLMflow_provider_error", "error", "condition"))
}

is_retryable_error <- function(error) {
  response <- error$resp %||% error$response
  status <- if (!is.null(error$status)) error$status else if (is.null(response)) NA_integer_ else
    tryCatch(httr2::resp_status(response), error = function(e) NA_integer_)
  is.na(status) || status %in% c(408, 409, 425, 429) || status >= 500
}

retry_after_seconds <- function(error) {
  response <- error$resp %||% error$response
  header <- if (!is.null(response)) {
    headers <- tryCatch(httr2::resp_headers(response), error = function(e) list())
    as.character(headers[["retry-after"]] %||% headers[["Retry-After"]] %||% "")
  } else ""
  body <- if (!is.null(error$response_body)) as.character(error$response_body) else
    if (!is.null(response)) tryCatch(httr2::resp_body_string(response), error = function(e) "") else ""
  candidate <- suppressWarnings(as.numeric(trimws(header)))
  if (is.na(candidate)) {
    match <- stringr::str_match(body, "(?i)retry(?:-after| in)[^0-9]*([0-9]+(?:\\.[0-9]+)?)\\s*(?:s|sec|seconds)?")
    candidate <- suppressWarnings(as.numeric(match[1, 2]))
  }
  if (is.na(candidate) || candidate < 0) NA_real_ else candidate
}

# Translate the compact registry contract into the JSON Schema expected by
# Gemini Interactions structured output.
build_gemini_json_schema <- function(response_schema) {
  keys <- as.character(unlist(response_schema$required_item_keys, use.names = FALSE))
  allowed <- as.character(unlist(response_schema$allowed_decisions, use.names = FALSE))
  item_schema <- list(
    type = "object",
    properties = list(
      decision = list(type = "string", enum = allowed),
      evidence = list(type = "string"),
      reason = list(type = "string")
    ),
    required = as.list(unlist(response_schema$required_item_fields, use.names = FALSE)),
    additionalProperties = FALSE
  )
  list(
    type = "object",
    properties = list(items = list(
      type = "object",
      properties = stats::setNames(rep(list(item_schema), length(keys)), keys),
      required = as.list(keys),
      additionalProperties = FALSE
    )),
    required = list("items"),
    additionalProperties = FALSE
  )
}

# Retry transient failures with capped exponential backoff. Client errors and
# malformed successful responses are not retried.
with_retries <- function(operation, provider, model, max_retries = 3,
                         retry_wait_seconds = 1, retry_backoff = 2,
                         rate_limit_seconds = 0) {
  if (!is.numeric(max_retries) || length(max_retries) != 1 || max_retries < 0 ||
      max_retries != as.integer(max_retries)) stop("max_retries must be a non-negative integer.", call. = FALSE)
  if (!is.numeric(retry_wait_seconds) || retry_wait_seconds < 0 ||
      !is.numeric(retry_backoff) || retry_backoff < 1) {
    stop("retry_wait_seconds must be non-negative and retry_backoff must be at least 1.", call. = FALSE)
  }
  total_attempts <- as.integer(max_retries) + 1L
  for (attempt in seq_len(total_attempts)) {
    enforce_rate_limit(rate_limit_seconds)
    result <- tryCatch(operation(), error = identity)
    if (!inherits(result, "condition")) return(result)
    detailed <- format_provider_error(result, provider, model, attempt)
    if (attempt == total_attempts || !is_retryable_error(result)) stop(detailed)
    base_wait <- retry_wait_seconds * retry_backoff^(attempt - 1)
    server_wait <- retry_after_seconds(detailed)
    wait <- max(base_wait, ifelse(is.na(server_wait), 0, server_wait))
    wait <- min(900, wait)
    if (wait > 0) {
      message("Retrying ", provider, "/", model, " after ", format(round(wait, 1), nsmall = 1), " seconds.")
      Sys.sleep(wait)
    }
  }
}

call_gemini <- function(prompt, model, temperature = 0, top_p = 0.1, timeout = 300,
                        api_key = NULL, project_id = NULL, response_schema = NULL) {
  if (is.null(api_key) || !nzchar(api_key)) {
    api_key <- get_required_env(c("GEMINI_API_KEY", "GOOGLE_GEMINI_KEY"))
  }
  project_id <- resolve_gemini_project(project_id)

  # Gemini Interactions is the current unified REST endpoint. The API key is
  # sent in a header, avoiding credentials in URLs and request logs.
  endpoint <- "https://generativelanguage.googleapis.com/v1beta/interactions"

  response_format <- list(type = "text", mime_type = "application/json")
  if (!is.null(response_schema)) {
    response_format$schema <- build_gemini_json_schema(response_schema)
  }
  body <- list(
    model = model,
    input = prompt,
    store = FALSE,
    response_format = response_format,
    generation_config = list(temperature = temperature, top_p = top_p)
  )

  req <- httr2::request(endpoint) |>
    httr2::req_headers(`x-goog-api-key` = api_key)
  if (nzchar(project_id)) {
    req <- httr2::req_headers(req, `x-goog-user-project` = project_id)
  }
  resp <- req |>
    httr2::req_body_json(body, auto_unbox = TRUE) |>
    httr2::req_options(timeout = timeout) |>
    httr2::req_perform()

  parsed <- httr2::resp_body_json(resp, simplifyVector = FALSE)
  # Interactions returns model output inside steps[]. Extract only text from
  # model_output steps and fail clearly if no usable output is present.
  text <- unlist(lapply(parsed$steps %||% list(), function(step) {
    if (!identical(step$type, "model_output")) return(character(0))
    unlist(lapply(step$content %||% list(), function(content) paste(content$text %||% "", collapse = "")), use.names = FALSE)
  }))
  result <- paste(text[nzchar(text)], collapse = "\n")
  if (!nzchar(result)) stop("Gemini Interaction completed without model output text.", call. = FALSE)
  attach_llm_usage(result, parsed$usage %||% parsed$usageMetadata, "gemini")
}

call_gemini_multimodal <- function(prompt, images, model, temperature = 0,
                                   timeout = 300, api_key = NULL,
                                   project_id = NULL) {
  if (is.null(api_key) || !nzchar(api_key)) {
    api_key <- get_required_env(c("GEMINI_API_KEY", "GOOGLE_GEMINI_KEY"))
  }
  project_id <- resolve_gemini_project(project_id)
  if (!is.list(images) || !length(images)) {
    stop("images must be a non-empty list of image payloads.", call. = FALSE)
  }

  image_parts <- lapply(images, function(image) {
    if (!is.list(image) || !nzchar(as.character(image$mime_type %||% "")) ||
        !nzchar(as.character(image$data %||% ""))) {
      stop("Each image must contain non-empty mime_type and data fields.", call. = FALSE)
    }
    list(inline_data = list(
      mime_type = as.character(image$mime_type),
      data = as.character(image$data)
    ))
  })
  body <- list(
    contents = list(list(parts = c(list(list(text = prompt)), image_parts))),
    generationConfig = list(temperature = temperature)
  )
  endpoint <- paste0(
    "https://generativelanguage.googleapis.com/v1beta/models/",
    utils::URLencode(model, reserved = TRUE), ":generateContent"
  )
  req <- httr2::request(endpoint) |>
    httr2::req_headers(`x-goog-api-key` = api_key)
  if (nzchar(project_id)) {
    req <- httr2::req_headers(req, `x-goog-user-project` = project_id)
  }
  resp <- req |>
    httr2::req_body_json(body, auto_unbox = TRUE) |>
    httr2::req_options(timeout = timeout) |>
    httr2::req_perform()
  parsed <- httr2::resp_body_json(resp, simplifyVector = FALSE)
  text <- unlist(lapply(parsed$candidates %||% list(), function(candidate) {
    unlist(lapply(candidate$content$parts %||% list(), function(part) {
      as.character(part$text %||% "")
    }), use.names = FALSE)
  }), use.names = FALSE)
  result <- paste(text[nzchar(text)], collapse = "\n")
  if (!nzchar(result)) {
    stop("Gemini multimodal response did not contain readable output text.", call. = FALSE)
  }
  attach_llm_usage(result, parsed$usage %||% parsed$usageMetadata, "gemini")
}

run_llm_multimodal <- function(prompt, images, provider = "gemini",
                               model = "gemini-3.5-flash-lite", temperature = 0,
                               timeout = 300, api_key = NULL, project_id = NULL,
                               max_retries = 3, retry_wait_seconds = 1,
                               retry_backoff = 2, rate_limit_seconds = 0, ...) {
  provider <- provider_alias(provider)
  if (!identical(provider, "gemini")) {
    stop("Figure-aware conversion currently requires provider = 'gemini'.", call. = FALSE)
  }
  attach_execution_time(function() with_retries(
    function() call_gemini_multimodal(
      prompt, images = images, model = model, temperature = temperature,
      timeout = timeout, api_key = api_key, project_id = project_id
    ), provider, model, max_retries, retry_wait_seconds, retry_backoff,
    rate_limit_seconds
  ))
}

call_openai <- function(prompt, model, temperature = 0, timeout = 300, api_key = NULL,
                        project_id = NULL, response_schema = NULL, reasoning_effort = NULL) {
  if (is.null(api_key) || !nzchar(api_key)) {
    api_key <- get_required_env("OPENAI_API_KEY")
  }
  if (is.null(project_id)) {
    project_id <- Sys.getenv("OPENAI_PROJECT_ID", unset = "")
  }

  body <- list(
    model = model,
    input = prompt
  )
  # GPT-5-family reasoning models reject the temperature parameter. Their
  # sampling behavior is controlled by the model, so omit it for compatibility.
  if (!grepl("^gpt-5", tolower(model)) || identical(reasoning_effort, "none")) {
    body$temperature <- temperature
  }
  if (!is.null(response_schema)) {
    body$text <- list(format = list(
      type = "json_schema",
      name = "scale_rating",
      strict = TRUE,
      schema = build_gemini_json_schema(response_schema)
    ))
  }
  if (!is.null(reasoning_effort)) {
    body$reasoning <- list(effort = reasoning_effort)
  }

  req <- httr2::request("https://api.openai.com/v1/responses") |>
    httr2::req_auth_bearer_token(api_key)

  if (nzchar(project_id)) {
    req <- httr2::req_headers(req, "OpenAI-Project" = project_id)
  }

  resp <- req |>
    httr2::req_body_json(body, auto_unbox = TRUE) |>
    httr2::req_options(timeout = timeout) |>
    httr2::req_perform()

  parsed <- httr2::resp_body_json(resp, simplifyVector = FALSE)
  if (!is.null(parsed$output_text)) {
    return(attach_llm_usage(parsed$output_text, parsed$usage, "openai"))
  }

  # Also accept Chat Completions responses when a compatible endpoint or
  # proxy returns the conventional choices/message/content shape.
  if (!is.null(parsed$choices[[1]]$message$content)) {
    return(attach_llm_usage(parsed$choices[[1]]$message$content, parsed$usage, "openai"))
  }

  text <- unlist(lapply(parsed$output %||% list(), function(output_item) {
    unlist(lapply(output_item$content, function(content_item) {
      content_item$text %||% ""
    }))
  }))

  result <- paste(text[nzchar(text)], collapse = "\n")
  if (!nzchar(result)) {
    stop("OpenAI response did not contain readable output text.", call. = FALSE)
  }
  attach_llm_usage(result, parsed$usage, "openai")
}

call_chatgpt_plan <- function(prompt, model, temperature = 0, timeout = 300,
                              response_schema = NULL, reasoning_effort = NULL) {
  if (is.null(model) || !nzchar(model)) {
    models <- chatgpt_plan_models(timeout = min(timeout, 60))
    if (!nrow(models)) stop("No ChatGPT plan model is available. Run chatgpt_plan_login() first.", call. = FALSE)
    model <- models$model[[1]]
  }
  result <- chatgpt_plan_bridge_call("run", list(
    model = model, input = prompt, temperature = temperature,
    reasoning_effort = reasoning_effort, response_schema = response_schema
  ), timeout = timeout)
  text <- as.character(result$text %||% "")
  if (!nzchar(text)) stop("ChatGPT plan response did not contain readable output text.", call. = FALSE)
  attach_llm_usage(text, result$usage, "chatgpt_plan")
}

claude_request_body <- function(prompt, model, temperature, response_schema = NULL) {
  body <- list(
    model = model,
    max_tokens = 8192,
    temperature = temperature,
    messages = list(list(role = "user", content = prompt))
  )
  # Haiku 5.5 rejects sampling parameters even if supplied as JSON null.
  if (grepl("^claude-haiku-5-5($|-)", tolower(model))) {
    body$temperature <- NULL
    if (!is.null(response_schema) && !identical(response_schema$type, "legacy_lines")) {
      body$output_config <- list(format = list(
        type = "json_schema", schema = build_gemini_json_schema(response_schema)
      ))
    }
  }
  body
}

call_claude <- function(prompt, model, temperature = 0, timeout = 300,
                        api_key = NULL, response_schema = NULL) {
  if (is.null(api_key) || !nzchar(api_key)) {
    api_key <- get_required_env(c("ANTHROPIC_API_KEY", "CLAUDE_API_KEY"))
  }

  # Anthropic Messages API. The scale prompt requires strict JSON and the
  # parser validates the response against the registered scale schema.
  body <- claude_request_body(prompt, model, temperature, response_schema)

  resp <- httr2::request("https://api.anthropic.com/v1/messages") |>
    httr2::req_headers(
      `x-api-key` = api_key,
      `anthropic-version` = "2023-06-01"
    ) |>
    httr2::req_body_json(body, auto_unbox = TRUE) |>
    httr2::req_options(timeout = timeout) |>
    httr2::req_perform()

  parsed <- httr2::resp_body_json(resp, simplifyVector = FALSE)
  text <- unlist(lapply(parsed$content %||% list(), function(content) {
    if (identical(content$type, "text")) content$text %||% "" else ""
  }), use.names = FALSE)
  result <- paste(text[nzchar(text)], collapse = "\n")
  if (!nzchar(result)) stop("Claude response did not contain readable output text.", call. = FALSE)
  attach_llm_usage(result, parsed$usage, "claude")
}

call_mistral <- function(prompt, model, temperature = 0, timeout = 300,
                         api_key = NULL, response_schema = NULL) {
  if (is.null(api_key) || !nzchar(api_key)) {
    api_key <- get_required_env("MISTRAL_API_KEY")
  }

  # Mistral exposes an OpenAI-compatible Chat Completions endpoint. JSON mode
  # is used for registered structured-response scales; the prompt itself also
  # contains the response instructions and is validated after the call.
  body <- list(
    model = model,
    messages = list(list(role = "user", content = prompt)),
    temperature = temperature
  )
  if (!is.null(response_schema)) {
    body$response_format <- list(type = "json_object")
  }

  resp <- httr2::request("https://api.mistral.ai/v1/chat/completions") |>
    httr2::req_auth_bearer_token(api_key) |>
    httr2::req_body_json(body, auto_unbox = TRUE) |>
    httr2::req_options(timeout = timeout) |>
    httr2::req_perform()

  parsed <- httr2::resp_body_json(resp, simplifyVector = FALSE)
  result <- parsed$choices[[1]]$message$content %||% ""
  if (is.list(result)) {
    result <- paste(vapply(result, function(item) as.character(item$text %||% ""), character(1)), collapse = "")
  }
  if (!nzchar(result)) stop("Mistral response did not contain readable output text.", call. = FALSE)
  attach_llm_usage(result, parsed$usage, "mistral")
}

call_ollama <- function(prompt, model, temperature = 0, timeout = 600,
                        api_key = NULL, response_schema = NULL) {
  base_url <- Sys.getenv("OLLAMA_BASE_URL", unset = "http://localhost:11434")
  endpoint <- paste0(sub("/$", "", base_url), "/api/chat")
  body <- list(
    model = model,
    messages = list(list(role = "user", content = prompt)),
    stream = FALSE,
    think = FALSE,
    options = list(temperature = temperature, num_ctx = 8192, num_predict = 1536)
  )
  if (!is.null(response_schema)) {
    # JSON mode is supported by Ollama and is more portable across local
    # models than passing the full provider-specific schema.
    body$format <- "json"
  }

  resp <- httr2::request(endpoint) |>
    httr2::req_body_json(body, auto_unbox = TRUE) |>
    httr2::req_options(timeout = timeout) |>
    httr2::req_perform()

  parsed <- httr2::resp_body_json(resp, simplifyVector = FALSE)
  result <- parsed$message$content %||% ""
  if (!nzchar(result)) stop("Ollama response did not contain readable output text.", call. = FALSE)
  usage <- list(
    prompt_eval_count = parsed$prompt_eval_count,
    eval_count = parsed$eval_count,
    total_duration = parsed$total_duration
  )
  attach_llm_usage(result, usage, "ollama")
}

`%||%` <- function(x, y) {
  if (is.null(x)) y else x
}

#' Call a supported LLM provider with user-owned API credentials.
#'
#' @param prompt Prompt text to send.
#' @param provider `"gemini"`, `"openai"`, `"chatgpt"`, `"claude"`,
#'   `"anthropic"`, `"mistral"`, or `"ollama"`.
#' @param model Model id.
#' @param temperature Sampling temperature. For GPT-5.6 models it is sent only
#'   when `reasoning_effort = "none"`; Claude Haiku 5.5 omits it.
#' @param top_p Gemini nucleus-sampling value; ignored by OpenAI and Claude.
#' @param timeout Maximum duration in seconds for each individual API attempt.
#' @param max_retries Maximum retries for transient failures.
#' @param retry_wait_seconds Initial exponential-backoff delay.
#' @param retry_backoff Multiplicative exponential-backoff factor.
#' @param rate_limit_seconds Minimum delay between requests in this R process.
#' @param api_key Optional in-memory API key.
#' @param project_id Optional provider project id. If supplied, Gemini sends it
#'   as the Google quota/billing project and OpenAI sends it as the project header.
#' @param response_schema Optional registered response schema.
#' @param reasoning_effort Optional Responses API reasoning effort, for example
#'   `"none"`, `"low"`, or `"medium"`. GPT-5.6 models require
#'   `"none"` when `temperature` is used; otherwise temperature is omitted.
#' @param return_metadata Whether to attach `scaleLLMflow_usage` and
#'   `scaleLLMflow_elapsed_seconds` attributes to the character response.
#'   Provider usage fields that are unavailable are `NA`.
#' @return A character response; with `return_metadata = TRUE`, it also includes
#'   usage and elapsed-time attributes.
#' @export
run_llm <- function(prompt, provider = "gemini", model = "gemini-3.5-flash-lite",
                    temperature = 0, top_p = 0.1, timeout = 300,
                    api_key = NULL, project_id = NULL, max_retries = 3,
                    retry_wait_seconds = 1, retry_backoff = 2,
                    rate_limit_seconds = 0, response_schema = NULL,
                    reasoning_effort = NULL, return_metadata = FALSE) {
  # RoB 2 deliberately uses the proposal's flat-line schema; provider JSON
  # schema enforcement would reject that response format before our validator.
  if (!is.null(response_schema) && identical(response_schema$type, "rob2_lines")) {
    response_schema <- NULL
  }
  provider <- provider_alias(provider)

  operation <- switch(provider,
    gemini = function() with_retries(
      function() call_gemini(prompt, model, temperature, top_p, timeout, api_key, project_id, response_schema),
      provider, model, max_retries, retry_wait_seconds, retry_backoff, rate_limit_seconds),
    openai = {
      if (is.null(reasoning_effort) && grepl("^gpt-5\\.6", tolower(model))) reasoning_effort <- "none"
      function() with_retries(
        function() call_openai(prompt, model, temperature, timeout, api_key, project_id, response_schema, reasoning_effort),
        provider, model, max_retries, retry_wait_seconds, retry_backoff, rate_limit_seconds)
    },
    chatgpt_plan = function() with_retries(
      function() call_chatgpt_plan(prompt, model, temperature, timeout, response_schema, reasoning_effort),
      provider, model %||% "auto", max_retries, retry_wait_seconds, retry_backoff, rate_limit_seconds),
    claude = function() with_retries(
      function() call_claude(prompt, model, temperature, timeout, api_key, response_schema),
      provider, model, max_retries, retry_wait_seconds, retry_backoff, rate_limit_seconds),
    mistral = function() with_retries(
      function() call_mistral(prompt, model, temperature, timeout, api_key, response_schema),
      provider, model, max_retries, retry_wait_seconds, retry_backoff, rate_limit_seconds),
    ollama = function() with_retries(
      function() call_ollama(prompt, model, temperature, timeout, api_key, response_schema),
      provider, model, max_retries, retry_wait_seconds, retry_backoff, rate_limit_seconds),
    NULL
  )
  if (is.null(operation)) stop("Unsupported provider: ", provider, call. = FALSE)
  result <- attach_execution_time(operation)
  if (isTRUE(return_metadata)) return(result)
  attributes(result) <- NULL
  result
}
