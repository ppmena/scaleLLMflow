test_that("Haiku 5.5 requests omit unsupported sampling parameters", {
  for (model in c("claude-haiku-5-5", "claude-haiku-5-5-20261201")) {
    for (temperature in list(0, NULL)) {
      body <- scaleLLMflow:::claude_request_body("article", model, temperature)
      expect_false(any(c("temperature", "top_p", "top_k") %in% names(body)))
      expect_identical(body$max_tokens, 8192)
      expect_identical(body$messages[[1]]$content, "article")
      json <- jsonlite::toJSON(body, auto_unbox = TRUE, null = "null")
      expect_false(grepl('"temperature"', json, fixed = TRUE))
    }
  }
})

test_that("older Claude models keep their temperature setting", {
  body <- scaleLLMflow:::claude_request_body("article", "claude-haiku-4-5", 0.2)
  expect_identical(body$temperature, 0.2)
})

test_that("Haiku 5.5 receives the registered structured response schema", {
  schema <- scaleLLMflow::resolve_prompt("pedro", "claude-haiku-5-5", provider = "claude")$metadata$response_schema
  body <- scaleLLMflow:::claude_request_body("article", "claude-haiku-5-5", 0, schema)
  expect_identical(body$output_config$format$type, "json_schema")
  expect_identical(body$output_config$format$schema, scaleLLMflow:::build_gemini_json_schema(schema))
  expect_false("temperature" %in% names(body))
})
