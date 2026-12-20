///|
#derive(Eq)
priv enum Kind {
  Pay
  Refund
}

///|
/// Only fully validated input becomes an Event. Original spellings remain in
/// SourceRow so a user can find the exact record in the unmodified export.
#derive(Eq)
priv struct Event {
  id : String
  order : String
  kind : Kind
  cents : Int64
  parent : String
  tick : Int64
}

///|
fn parse_event(row : SourceRow) -> Result[Event, String] {
  let f = row.fields
  if !valid_id(f[0]) {
    return Err("EVENT_ID")
  }
  if !valid_id(f[1]) {
    return Err("ORDER_ID")
  }
  let kind = match f[2] {
    "PAY" | "支付" => Pay
    "REFUND" | "退款" => Refund
    _ => return Err("KIND")
  }
  guard read_cents(f[3]) is Some(cents) else { return Err("AMOUNT") }
  if kind == Pay && f[4] != "" {
    return Err("PAY_REFERENCE")
  }
  if kind == Refund {
    if !valid_id(f[4]) {
      return Err("ORIGINAL_ID")
    }
    if f[4] == f[0] {
      return Err("SELF_REFERENCE")
    }
  }
  guard stamp(f[5]) is Some(tick) else { return Err("TIME") }
  Ok({ id: f[0], order: f[1], kind, cents, parent: f[4], tick, })
}

///|
#derive(Eq)
priv enum Status {
  Included
  Review
  Ignored
  Blocked
}

///|
/// One record per source row. No transaction amount is read from an Err.
priv struct Record {
  row : SourceRow
  event : Result[Event, String]
  mut status : Status
  mut code : String
  mut peer : Int32
  mut linked_total : Int64?
  mut gap : Int32?
}

///|
fn new_record(row : SourceRow) -> Record {
  let event = parse_event(row)
  let (status, code) = match event {
    Err(code) => (Blocked, code)
    Ok(e) => (Included, if e.kind == Pay { "PAY_OK" } else { "REFUND_OK" })
  }
  { row, event, status, code, peer: 0, linked_total: None, gap: None, }
}

///|
fn Record::decide(
  self : Record,
  state : Status,
  code : String,
  peer : Int32,
) -> Unit {
  self.status = state
  self.code = code
  self.peer = peer
}

///|
fn equivalent(a : Record, b : Record) -> Bool {
  match (a.event, b.event) {
    (Ok(x), Ok(y)) => x == y
    _ => a.row.fields == b.row.fields
  }
}

///|
/// Compare every row against one representative. If a conflicting row exists
/// all variants are withheld, including the representative. Each line points
/// to a real incompatible row. Never let input order choose a winning amount.
fn deduplicate(records : Array[Record]) -> Map[String, Record] {
  let all : Map[String, Array[Record]] = Map([])
  for r in records {
    let id = r.row.fields[0]
    if valid_id(id) {
      all.get_or_init(id, () => []).push(r)
    }
  }
  let index : Map[String, Record] = Map([])
  for id, group in all {
    let first = group[0]
    index[id] = first
    if group.length() < 2 {
      continue
    }
    let mut conflict = 0
    for r in group {
      if !equivalent(first, r) {
        conflict = r.row.line
        break
      }
    }
    if conflict != 0 {
      for r in group {
        let peer = if equivalent(first, r) { conflict } else { first.row.line }
        r.decide(Blocked, "ID_CONFLICT", peer)
      }
    } else if first.status == Included {
      for i in 1..<group.length() {
        group[i].decide(Ignored, "REPEATED_ROW", first.row.line)
      }
    }
  }
  index
}
