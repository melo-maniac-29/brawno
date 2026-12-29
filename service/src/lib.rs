mod catalog;

use worker::*;

#[event(fetch)]
async fn fetch(mut req: Request, _env: Env, _ctx: Context) -> Result<Response> {
    let body = req.text().await?;
    if req.path() == "/read" {
        return Response::ok(body.len().to_string());
    }
    match fit_plan::read_strictly(&body, catalog::is_timed) {
        Ok(plan) => Response::ok(format!("ok {}", plan.routines.len())),
        Err(e) => Response::error(format!("{e:#}").chars().take(300).collect::<String>(), 400),
    }
}
