///|
priv struct SourceRow {
  line : Int32
  fields : Array[String]
}

///|
priv struct InputError {
  code : String
  line : Int32
}

///|
#derive(Eq)
priv enum FieldState {
  Start
  Plain
  Quoted
  Closed
}

///|
/// Bind by name, not column position. Extra columns may contain personal
/// information, so stop before making a report about an unknown schema.
fn heading_index(s : String) -> Int32 {
  match s.trim().to_owned() {
    "流水号" | "event_id" => 0
    "订单号" | "order_id" => 1
    "类型" | "kind" => 2
    "金额" | "amount" => 3
    "原支付流水号" | "original_id" => 4
    "时间" | "occurred_at" => 5
    _ => -1
  }
}

///|
const MAX_ROWS : Int32 = 50000

///|
const MAX_UNITS : Int32 = 8388608

///|
/// Parse a bounded UTF-8 (already decoded) comma-delimited file in one pass.
/// Blank physical lines are skipped; an empty quoted field is still a field.
/// A synthetic final LF closes the last record, never a quoted field.
fn parse_table(source : String) -> Result[Array[SourceRow], InputError] {
  if source.length() > MAX_UNITS {
    return Err({ code: "FILE_SIZE", line: 0, })
  }
  let rows : Array[SourceRow] = []
  let layout : Array[Int32] = Array::make(6, -1)
  let mut header = false
  let mut line = 1
  let mut start_line = 1
  let mut state = Start
  let mut after_cr = false
  let mut first_char = true
  let mut width = 0
  let field = StringBuilder()
  let mut cells : Array[String] = []
  let chars = source.iter()
  for ;; {
    let next = chars.next()
    let raw = next.unwrap_or('\n')
    if first_char {
      first_char = false
      if raw == '\uFEFF' {
        continue
      }
    }
    if next is None && state == Quoted {
      return Err({ code: "OPEN_QUOTE", line: start_line, })
    }
    if after_cr && raw == '\n' {
      after_cr = false
      if next is None {
        break
      }
      continue
    }
    after_cr = raw == '\r'
    let c = if after_cr { '\n' } else { raw }
    if c == '\u0000' {
      return Err({ code: "INVALID_TEXT", line, })
    }
    if state != Quoted && (c == ',' || c == '\n') {
      let blank = cells.is_empty() && state == Start && c == '\n'
      if !blank {
        cells.push(field.to_string())
        if cells.length() > 6 || (cells.length() == 6 && c == ',') {
          return Err({ code: "FIELD_COUNT", line: start_line, })
        }
      }
      field.reset()
      width = 0
      state = Start
      if c == '\n' {
        if !blank {
          if cells.length() != 6 {
            return Err({ code: "FIELD_COUNT", line: start_line, })
          }
          if !header {
            for index, label in cells {
              let dest = heading_index(label)
              if dest < 0 || layout[dest] != -1 {
                return Err({ code: "HEADER", line: start_line, })
              }
              layout[dest] = index
            }
            header = true
          } else {
            if rows.length() == MAX_ROWS {
              return Err({ code: "ROW_LIMIT", line: start_line, })
            }
            let ordered = layout.map(i => cells[i])
            rows.push({ line: start_line, fields: ordered, })
          }
          cells = []
        }
        line += 1
        start_line = line
      }
    } else {
      width += 1
      if width > 512 {
        return Err({ code: "FIELD_SIZE", line: start_line, })
      }
      if c == '"' {
        match state {
          Start => state = Quoted
          Quoted => state = Closed
          Closed => {
            field.write_char('"')
            state = Quoted
          }
          Plain => return Err({ code: "UNEXPECTED_QUOTE", line, })
        }
      } else {
        if state == Closed {
          return Err({ code: "TRAILING_CHAR", line, })
        }
        if state == Start {
          state = Plain
        }
        field.write_char(c)
        if c == '\n' {
          line += 1
        }
      }
    }
    if next is None {
      break
    }
  }
  if rows.is_empty() {
    return Err({ code: "NO_DATA", line: 0, })
  }
  Ok(rows)
}
