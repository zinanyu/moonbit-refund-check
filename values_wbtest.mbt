///|
test "amounts normalize to exact cents and round-trip across large sums" {
  @test.assert_eq(read_cents("0.01"), Some(1L))
  @test.assert_eq(read_cents("000012.3"), Some(1230L))
  @test.assert_eq(read_cents("12"), Some(1200L))
  @test.assert_eq(read_cents("9999999999.99"), Some(999999999999L))
  @test.assert_eq(money(999999999999L * 50000L), "499999999999500.00")
  @test.assert_eq(money(-7L), "-0.07")
  @test.assert_eq(money(0L), "0.00")
  for n in 1..<10001 {
    @test.assert_eq(read_cents(money(n.to_int64())), Some(n.to_int64()))
  }
}

///|
test "ambiguous money is never rounded or silently converted" {
  for
    bad in [
      "", "0", "00.0", "0.00", "2.", ".5", "-2", "+2", "0.005", "1,000", "1e3", "¥4.00",
      "1.0.0", "1 0", "３.００", "10000000000", "12345678901234", " 1.2",
    ] {
    @test.assert_eq(read_cents(bad), None, msg=bad)
  }
}

///|
test "calendar dates, leap days and midnight windows" {
  @test.assert_eq(stamp("0001-01-01 00:00:00"), Some(0L))
  @test.assert_eq(stamp("9999-12-31T23:59:59"), Some(315537897599L))
  @test.assert_eq(stamp("2000-02-29T00:00:00"), Some(63087379200L))
  @test.assert_eq(stamp("2026-01-01T00:00:01"), stamp("2026-01-01 00:00:01"))
  for
    bad in [
      "2026/01/02 13:00:00", "2026-01-01", "1900-02-29 00:00:00", "2026-04-31 11:22:33",
      "2026-00-01 11:11:11", "0000-01-01 00:00:00", "2026-01-01 24:00:00", "2026-01-01 10:60:00",
      "2026-01-01 10:00:60", "2026-01-0a 10:00:05", "2026-01-01 13:00:00Z",
    ] {
    @test.assert_eq(stamp(bad), None, msg=bad)
  }
}

///|
test "opaque IDs reject invisible marks and preserve non-ASCII text" {
  assert_true(valid_id("测试单-🧾-01"))
  assert_true(valid_id("ID,22"))
  assert_false(valid_id(""))
  assert_false(valid_id("   "))
  assert_false(valid_id("S01 "))
  assert_false(valid_id("A\nB"))
  assert_false(valid_id("a\u202eb"))
  assert_false(valid_id(String::make(81, 'a')))
}
