///|
/// Quote every CSV cell. For untrusted free text which spreadsheet programs
/// might treat as a formula, a date or a numeric ID, prefix an apostrophe.
/// Numeric amounts and source line numbers are rendered by this program.
fn csv_cell(text : String, literal~ : Bool = false) -> String {
  let mut prefix = ""
  if literal && text != "" {
    // Protect all identifiers and invalid amounts. No formula-detection
    // heuristic is required and very long numeric IDs stay identifiable.
    prefix = "'"
  }
  let escaped = text.replace_all(old="\"", new="\"\"")
  "\"\{prefix}\{escaped}\""
}

///|
fn detail_csv(r : Record) -> String {
  let d = detail(r)
  let state = match r.status {
    Blocked => "暂缓计入"
    Review => "计入并复核"
    Ignored => "重复跳过"
    Included => "正常计入"
  }
  let kind = match r.event {
    Ok(e) => if e.kind == Pay { "支付" } else { "退款" }
    Err(_) => d.kind
  }
  let invalid = r.event is Err(_)
  let peer = if r.peer == 0 { "" } else { r.peer.to_string() }
  [
    csv_cell(d.line.to_string()),
    csv_cell(state),
    csv_cell(d.event_id, literal=true),
    csv_cell(d.order_id, literal=true),
    csv_cell(kind, literal=invalid),
    csv_cell(d.amount, literal=invalid),
    csv_cell(d.original_id, literal=true),
    csv_cell(d.occurred_at, literal=true),
    csv_cell(peer),
    csv_cell(d.group_refunds.unwrap_or("")),
    csv_cell(d.code),
    csv_cell(d.message),
  ].join(",")
}

///|
/// Return a UTF-8 CSV report with BOM. Empty string means a structurally
/// invalid file; call audit_csv to see the blocking diagnostic.
/// With issues_only, include ignored, blocked and review rows.
#export_name("review_csv")
pub fn review_csv(
  source : String,
  window_seconds : Int32,
  issues_only : Bool,
) -> String {
  guard reconcile(source, window_seconds) is Ok(records) else { return "" }
  let out = StringBuilder()
  out.write_string(
    "\uFEFF来源行,处理,流水号,订单号,类型,金额,原支付流水号,时间,关联行,关联退款合计,原因代码,核对说明\r\n",
  )
  for r in records {
    if issues_only && r.status == Included {
      continue
    }
    out.write_string(detail_csv(r))
    out.write_string("\r\n")
  }
  out.to_string()
}
