///|
/// The browser keeps integer timestamps as decimal strings.
#export_name("auditTrace")
pub fn audit_trace(input : String) -> String {
  let report = @engine.audit(input) catch {
    @engine.Invalid(n, message) => {
      let data : Json = { "error": message, "line": n }
      return data.stringify()
    }
  }
  @json.to_json(report).stringify()
}
