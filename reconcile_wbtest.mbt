///|
fn checked(body : String, window~ : Int32 = 120) -> Array[Record] raise {
  match reconcile(HEADER + body, window) {
    Ok(rows) => rows
    Err(err) => fail("unexpected file error \{err.code}, line \{err.line}")
  }
}

///|
test "partial refunds, refund before parent in the file, equivalent repeats" {
  let rows = checked(
    "R1,O,REFUND,30,P,2026-07-01 09:00:00\n" +
    "P,O,PAY,100.00,,2026-06-30 18:01:01\n" +
    "R2,O,退款,20.00,P,2026-07-02T10:05:00\n" +
    "R2,O,REFUND,20,P,2026-07-02 10:05:00\n" +
    "P,O,支付,0100.0,,2026-06-30T18:01:01\n",
  )
  @test.assert_eq(rows.map(r => r.code), [
    "REFUND_OK", "PAY_OK", "REFUND_OK", "REPEATED_ROW", "REPEATED_ROW",
  ])
  @test.assert_eq(rows.map(r => r.peer), [3, 0, 3, 4, 3])
  @test.assert_eq(rows[1].linked_total, Some(5000L))
}

///|
test "whole conflicting ID group is withheld and affected references are explicit" {
  let rows = checked(
    "A,1,PAY,123,,2026-07-01 00:00:00\n" +
    "A,1,PAY,123,,2026-07-01 00:00:00\n" +
    "A,1,PAY,12.3,,2026-07-01 00:00:00\n" +
    "B,1,REFUND,5,A,2026-07-02 00:00:00\n" +
    "X,2,PAY,12,,2026-07-01 00:00:00\n" +
    "X,2,PAY,12,,not-a-date\n",
  )
  @test.assert_eq(rows.map(r => r.code), [
    "ID_CONFLICT", "ID_CONFLICT", "ID_CONFLICT", "UNUSABLE_PAYMENT", "ID_CONFLICT",
    "ID_CONFLICT",
  ])
  @test.assert_eq(rows.map(r => r.peer), [4, 4, 2, 2, 7, 6])
  assert_true(rows.iter().all(r => r.status == Blocked))
}

///|
test "refund linkage is not inferred from the order or row position" {
  let rows = checked(
    "A,001,PAY,10,,2026-01-02 10:00:00\n" +
    "B,1,REFUND,1,A,2026-01-03 00:00:00\n" +
    "C,001,REFUND,8,A,2026-01-02 09:59:59\n" +
    "D,001,REFUND,2,A,2026-01-02 10:00:00\n" +
    "E,001,REFUND,3,F,2026-01-02 11:00:00\n" +
    "G,001,REFUND,1,D,2026-01-02 11:00:00\n" +
    "H,001,REFUND,4,H,2026-01-02 11:00:00",
  )
  @test.assert_eq(rows.map(r => r.code), [
    "PAY_OK", "ORDER_MISMATCH", "BEFORE_PAYMENT", "REFUND_OK", "MISSING_PAYMENT",
    "NOT_PAYMENT", "SELF_REFERENCE",
  ])
  @test.assert_eq(rows[0].linked_total, Some(200L))
}

///|
test "full refund is valid while even one excess cent withholds the full refund group" {
  let file = "S,Z,PAY,1.00,,2024-02-29 09:01:00\n" +
    "A,Z,REFUND,0.60,S,2024-02-29 09:01:01\n" +
    "B,Z,REFUND,0.39,S,2024-02-29 09:01:01\n" +
    "C,Z,REFUND,0.01,S,2024-03-01 11:00:00\n"
  let exact = checked(file)
  assert_true(exact.iter().all(r => r.status == Included))
  @test.assert_eq(exact[0].linked_total, Some(100L))
  let extra = checked(file + "D,Z,REFUND,0.01,S,2024-03-03 13:00:00")
  @test.assert_eq(extra.map(r => r.code), [
    "PAY_OK", "OVER_REFUND", "OVER_REFUND", "OVER_REFUND", "OVER_REFUND",
  ])
  @test.assert_eq(extra[3].linked_total, Some(101L))
  @test.assert_eq(extra[4].peer, 2)
}

///|
test "nearby alerts are inclusive across midnight, with no silent removal" {
  let s = "T1,A,PAY,5,,2025-12-31 23:59:00\n" +
    "T3,A,PAY,5.00,,2026-01-01 00:03:01\n" +
    "T2,A,PAY,5,,2026-01-01 00:01:00\n" +
    "T4,A,PAY,2,,2026-01-01 00:01:00\n" +
    "T5,B,PAY,5,,2026-01-01 00:01:00"
  let rows = checked(s)
  @test.assert_eq(rows.map(r => r.code), [
    "NEAR_PAYMENT", "PAY_OK", "NEAR_PAYMENT", "PAY_OK", "PAY_OK",
  ])
  @test.assert_eq(rows[0].peer, 4)
  @test.assert_eq(rows[2].gap, Some(120))
  assert_true(checked(s, window=0).iter().all(r => r.status == Included))
  assert_true(checked(s, window=119).iter().all(r => r.status == Included))
}

///|
test "shortest time gap wins, including simultaneous independent payments" {
  let rows = checked(
    "A,O,PAY,5,,2026-12-01 00:00:09\n" +
    "B,O,PAY,5,,2026-12-01 00:00:01\n" +
    "C,O,PAY,5,,2026-12-01 00:00:20\n" +
    "D,O,PAY,5,,2026-12-01 00:00:09",
  )
  @test.assert_eq(rows.map(r => r.peer), [5, 2, 5, 2])
  @test.assert_eq(rows[0].gap, Some(0))
  assert_true(rows.iter().all(r => r.status == Review))
}

///|
test "invalid fields never create a transaction" {
  let rows = checked(
    ",O,PAY,3,,2026-01-01 00:00:00\n" +
    "A,,PAY,3,,2026-01-01 00:00:00\n" +
    "B,O,CANCEL,3,,2026-01-01 00:00:00\n" +
    "C,O,PAY,3.001,,2026-01-01 00:00:00\n" +
    "D,O,PAY,3,C,2026-01-01 00:00:00\n" +
    "E,O,REFUND,3,,2026-01-01 00:00:00\n" +
    "F,O,PAY,3,,2026-02-29 00:00:00\n" +
    "G,O,REFUND,3,C,2026-03-01 00:00:00\n",
  )
  @test.assert_eq(rows.map(r => r.code), [
    "EVENT_ID", "ORDER_ID", "KIND", "AMOUNT", "PAY_REFERENCE", "ORIGINAL_ID", "TIME",
    "UNUSABLE_PAYMENT",
  ])
  for bad in [-1, 86401] {
    guard reconcile("", bad) is Err(e) else { fail("window accepted") }
    @test.assert_eq(e.code, "WINDOW")
  }
}
