///|
#derive(@json.ToJson)
priv struct Summary {
  rows : Int32
  included : Int32
  review : Int32
  ignored : Int32
  blocked : Int32
  payments : Int32
  refunds : Int32
  paid : String
  refunded : String
  net : String
}

///|
fn summarize(records : Array[Record]) -> Summary {
  let mut paid = 0L
  let mut refunded = 0L
  let mut payments = 0
  let mut refunds = 0
  let mut blocked = 0
  let mut ignored = 0
  let mut review = 0
  for r in records {
    match r.status {
      Blocked => {
        blocked += 1
        continue
      }
      Ignored => {
        ignored += 1
        continue
      }
      Review => review += 1
      Included => ()
    }
    guard r.event is Ok(e) else { abort("invalid counted record") }
    match e.kind {
      Pay => {
        payments += 1
        paid += e.cents
      }
      Refund => {
        refunds += 1
        refunded += e.cents
      }
    }
  }
  {
    rows: records.length(),
    included: payments + refunds,
    review,
    ignored,
    blocked,
    payments,
    refunds,
    paid: money(paid),
    refunded: money(refunded),
    net: money(paid - refunded),
  }
}

///|
#derive(@json.ToJson)
priv struct Detail {
  line : Int32
  event_id : String
  order_id : String
  kind : String
  amount : String
  original_id : String
  occurred_at : String
  state : String
  code : String
  message : String
  related_line : Int32?
  group_refunds : String?
  gap_seconds : Int32?
}

///|
fn detail(r : Record) -> Detail {
  let f = r.row.fields
  let (kind, amount) = match r.event {
    Ok(e) => (if e.kind == Pay { "PAY" } else { "REFUND" }, money(e.cents))
    Err(_) => (f[2], f[3])
  }
  let state = match r.status {
    Blocked => "blocked"
    Ignored => "ignored"
    Review => "review"
    Included => "included"
  }
  {
    line: r.row.line,
    event_id: f[0],
    order_id: f[1],
    kind,
    amount,
    original_id: f[4],
    occurred_at: f[5],
    state,
    code: r.code,
    message: reason(r),
    related_line: if r.peer == 0 {
      None
    } else {
      Some(r.peer)
    },
    group_refunds: r.linked_total.map(money),
    gap_seconds: r.gap,
  }
}

///|
#derive(@json.ToJson)
priv struct Failure {
  code : String
  line : Int32
  message : String
}

///|
#derive(@json.ToJson)
priv struct Report {
  schema : String
  window_seconds : Int32
  error : @json.Json
  summary : @json.Json
  records : Array[Detail]
}

///|
/// Audit a decoded, comma-delimited ledger. On a structural error, no partial
/// totals are returned. A review flag never subtracts a distinct payment.
/// A window of 0 disables proximity alerts. Money is always a decimal string.
#export_name("audit_csv")
pub fn audit_csv(source : String, window_seconds : Int32) -> String {
  let schema = "refund-check/v1"
  let result : Report = match reconcile(source, window_seconds) {
    Err(e) => {
      let msg = input_message(e.code)
      let error : Failure = { code: e.code, line: e.line, message: msg, }
      {
        schema,
        window_seconds,
        error: @json.to_json(error),
        summary: @json.Json::null(),
        records: [],
      }
    }
    Ok(records) =>
      {
        schema,
        window_seconds,
        error: @json.Json::null(),
        summary: @json.to_json(summarize(records)),
        records: records.map(detail),
      }
  }
  @json.to_json(result).stringify()
}
