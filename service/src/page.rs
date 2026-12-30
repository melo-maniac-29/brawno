//! The page a shared link opens in a browser: the plan's name, and a way into the app.

/// Nothing from outside the page may be loaded or run.
pub const POLICY: &str = "default-src 'none'; style-src 'unsafe-inline'";

fn escape(text: &str) -> String {
    text.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&#39;")
}

fn page(title: &str, body: &str) -> String {
    format!(
        "<!doctype html><html lang=\"en\"><meta charset=\"utf-8\">\
         <meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>{title}</title>\
         <style>body{{font:18px/1.5 system-ui;margin:24px;color-scheme:light dark}}a{{display:inline-block;padding:12px 0}}</style>\
         <h1>{title}</h1>{body}</html>"
    )
}

/// `id` is checked to be a plan's id before it gets here.
pub fn plan(id: &str, title: &str, author: &str) -> String {
    let body = format!(
        "<p>A training plan by {}, in Brawno.</p><a href=\"brawno://plan/{id}\">Open in Brawno</a>",
        escape(author)
    );
    page(&escape(title), &body)
}

/// `code` is checked to be a code's letters. Nothing is looked up, so the page tells a guesser nothing.
pub fn team(code: &str) -> String {
    let body = format!(
        "<p>A team workout in Brawno. The code is <b>{code}</b>.</p><a href=\"brawno://join/{code}\">Open in Brawno</a>"
    );
    page("Train together", &body)
}

pub fn gone() -> String {
    page(
        "This plan is not there",
        "<p>It may have been taken down.</p>",
    )
}
