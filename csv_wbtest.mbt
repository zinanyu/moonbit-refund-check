///|
const HEADER : String = "event_id,order_id,kind,amount,original_id,occurred_at\n"

///|
fn problem(s : String) -> (String, Int32) {
  match parse_table(s) {
    Err(e) => (e.code, e.line)
    Ok(_) => ("UNEXPECTED_SUCCESS", -1)
  }
}

///|
test "BOM, fields by name, commas, escaped quotes, newlines and physical locations" {
  let source = "\uFEFF订单号,金额,类型,原支付流水号,时间,流水号\r\n" +
    "\"A, B\",20,支付,,2026-12-01 00:00:00,\"T\"\"1\"\r\n" +
    "\r\n\"a\r\nb\",8.00,退款,T,2026-12-01 00:00:01,R01\n" +
    "末行,2,支付,,2026-12-01 00:00:02,😀"
  guard parse_table(source) is Ok(rows) else { fail("CSV rejected") }
  @test.assert_eq(rows.length(), 3)
  @test.assert_eq(rows[0].fields, [
    "T\"1", "A, B", "支付", "20", "", "2026-12-01 00:00:00",
  ])
  @test.assert_eq(rows[1].line, 4)
  @test.assert_eq(rows[1].fields[1], "a\nb")
  @test.assert_eq(rows[2].line, 6)
  @test.assert_eq(rows[2].fields[0], "😀")
}

///|
test "blank lines, bare CR, final empty cell and quoted empty fields" {
  for end in ["", "\n", "\r", "\r\n"] {
    let source = "\n" + HEADER + "\rE,O,PAY,2,\"\",\r\rP,T,PAY,1,,x" + end
    guard parse_table(source) is Ok(rows) else { fail("CSV rejected") }
    @test.assert_eq(rows.map(r => r.line), [4, 6])
    @test.assert_eq(rows[0].fields[4], "")
    @test.assert_eq(rows[0].fields[5], "")
  }
}

///|
test "fail closed on structural defects, including after valid data" {
  @test.assert_eq(problem(""), ("NO_DATA", 0))
  @test.assert_eq(problem(HEADER), ("NO_DATA", 0))
  @test.assert_eq(
    problem("event_id,order_id,kind,amount,时间,时间\n"),
    ("HEADER", 1),
  )
  @test.assert_eq(problem("event_id,order_id,kind,amount,x,t\n"), ("HEADER", 1))
  @test.assert_eq(problem(HEADER + "t,b,p,q,r,\"x\ny"), ("OPEN_QUOTE", 2))
  @test.assert_eq(
    problem(HEADER + "T,O,p,q,,c\n\"ab\"c,y,p,q,r,r"),
    ("TRAILING_CHAR", 3),
  )
  @test.assert_eq(problem(HEADER + "t\"2,b,p,q,r,t"), ("UNEXPECTED_QUOTE", 2))
  @test.assert_eq(problem(HEADER + "x,y,z,a,,b,"), ("FIELD_COUNT", 2))
  @test.assert_eq(problem(HEADER + "a,b,c,d,e"), ("FIELD_COUNT", 2))
  @test.assert_eq(problem(HEADER + "a,b,c,d,e,\u0000"), ("INVALID_TEXT", 2))
  @test.assert_eq(problem(HEADER + String::make(513, 'A')), ("FIELD_SIZE", 2))
}
