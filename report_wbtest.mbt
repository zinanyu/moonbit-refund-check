///|
test "totals distinguish counted, flagged, ignored and blocked rows" {
  let body = "P,A,PAY,0.30,,2026-01-01 12:00:00\n" +
    "Q,A,PAY,0.30,,2026-01-01 12:00:10\n" +
    "R,A,REFUND,0.10,P,2026-01-01 12:00:12\n" +
    "R,A,REFUND,0.10,P,2026-01-01 12:00:12\n" +
    "S,A,REFUND,0.55,Z,2026-01-01 12:00:14"
  let s = summarize(checked(body))
  @test.assert_eq(s.paid, "0.60")
  @test.assert_eq(s.refunded, "0.10")
  @test.assert_eq(s.net, "0.50")
  @test.assert_eq(s.included, 3)
  @test.assert_eq(s.review, 2)
  @test.assert_eq(s.ignored, 1)
  @test.assert_eq(s.blocked, 1)
  @test.assert_eq(s.included + s.ignored + s.blocked, s.rows)
  let result = audit_csv(HEADER + body, 120)
  assert_true(result.contains("\"net\":\"0.50\""))
  assert_true(result.contains("\"gap_seconds\":10"))
  assert_true(result.contains("\"error\":null"))
}

///|
test "even late malformed records suppress all totals and reports" {
  let bad = HEADER + "P,O,PAY,1,,2026-01-01 10:00:00\nwrong-width"
  let result = audit_csv(bad, 120)
  assert_true(result.contains("\"summary\":null"))
  assert_true(result.contains("\"records\":[]"))
  assert_true(result.contains("\"line\":3"))
  @test.assert_eq(review_csv(bad, 120, false), "")
}

///|
test "CSV protects identifiers, user-controlled values, quotes and newlines" {
  let src = HEADER +
    "\"=1+1\",\"0001\",PAY,0.01,,2026-01-01 10:00:00\n" +
    "\"T\"\"01\",A,@unknown,+4,@F,\"x\ny\""
  let all = review_csv(src, 120, false)
  let issues = review_csv(src, 120, true)
  assert_true(all.has_prefix("\uFEFF来源行"))
  assert_true(all.contains("\"'=1+1\""))
  assert_true(all.contains("\"'0001\""))
  assert_true(all.contains("\"0.01\""))
  assert_false(issues.contains("=1+1"))
  assert_true(issues.contains("\"'T\"\"01\""))
  assert_true(issues.contains("\"'@unknown\""))
  assert_true(issues.contains("\"'+4\""))
  assert_true(issues.contains("\"'x\ny\""))
}
