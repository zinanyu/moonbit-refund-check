///|
priv struct Payment {
  event : Event
  record : Record
  refunds : Array[Record]
  mut claimed : Int64
}

///|
/// Resolve the complete file before joining. A referenced payment may occur
/// later in the export. A refund of another refund is not a charge reversal.
fn link_refunds(
  records : Array[Record],
  index : Map[String, Record],
) -> Array[Payment] {
  let by_id : Map[String, Payment] = Map([])
  let payments : Array[Payment] = []
  for r in records {
    guard r.event is Ok(e) else { continue }
    if r.status == Included && e.kind == Pay {
      let p : Payment = { event: e, record: r, refunds: [], claimed: 0L, }
      by_id[e.id] = p
      payments.push(p)
    }
  }
  for r in records {
    guard r.event is Ok(e) else { continue }
    if r.status != Included || e.kind != Refund {
      continue
    }
    guard by_id.get(e.parent) is Some(p) else {
      match index.get(e.parent) {
        None => r.decide(Blocked, "MISSING_PAYMENT", 0)
        Some(other) => {
          // A syntactically valid refund is never a payment, even when
          // its own status changes during this pass.
          let code = if other.event is Ok(a) &&
            a.kind == Refund &&
            other.code != "ID_CONFLICT" {
            "NOT_PAYMENT"
          } else {
            "UNUSABLE_PAYMENT"
          }
          r.decide(Blocked, code, other.row.line)
        }
      }
      continue
    }
    let link = p.record.row.line
    if e.order != p.event.order {
      r.decide(Blocked, "ORDER_MISMATCH", link)
    } else if e.tick < p.event.tick {
      r.decide(Blocked, "BEFORE_PAYMENT", link)
    } else {
      r.peer = link
      p.refunds.push(r)
      p.claimed += e.cents
    }
  }
  for p in payments {
    p.record.linked_total = Some(p.claimed)
    for r in p.refunds {
      r.linked_total = Some(p.claimed)
      if p.claimed > p.event.cents {
        r.decide(Blocked, "OVER_REFUND", p.record.row.line)
      }
    }
  }
  payments
}

///|
fn near(a : Payment, b : Payment, gap : Int32) -> Unit {
  let r = a.record
  let peer = b.record.row.line
  if r.gap is Some(previous) &&
    (previous < gap || (previous == gap && r.peer <= peer)) {
    return
  }
  r.decide(Review, "NEAR_PAYMENT", peer)
  r.gap = Some(gap)
}

///|
/// Adjacent entries in a sorted (order, amount) partition are enough to
/// identify every payment with a neighbour inside the review window.
fn nearby(payments : Array[Payment], seconds : Int32) -> Unit {
  if seconds == 0 {
    return
  }
  payments.sort_by_key(p => {
    (p.event.order, p.event.cents, p.event.tick, p.record.row.line)
  })
  for i in 1..<payments.length() {
    let a = payments[i - 1]
    let b = payments[i]
    if a.event.order == b.event.order && a.event.cents == b.event.cents {
      let gap = b.event.tick - a.event.tick
      if gap <= seconds.to_int64() {
        near(a, b, gap.to_int())
        near(b, a, gap.to_int())
      }
    }
  }
}

///|
fn reconcile(
  source : String,
  window_seconds : Int32,
) -> Result[Array[Record], InputError] {
  if window_seconds < 0 || window_seconds > 86400 {
    return Err({ code: "WINDOW", line: 0, })
  }
  let rows = match parse_table(source) {
    Ok(data) => data
    Err(e) => return Err(e)
  }
  let records = rows.map(new_record)
  let index = deduplicate(records)
  let payments = link_refunds(records, index)
  nearby(payments, window_seconds)
  Ok(records)
}
