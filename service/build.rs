//! Bakes "which shipped exercises exist, and are they done for time" into the service, so that no
//! request spends its processor time reading the 250 KB catalogue.
use std::{collections::HashMap, env, fs, path::Path};

fn main() {
    let read = |name: &str| {
        let path = format!("../assets/{name}");
        println!("cargo:rerun-if-changed={path}");
        fs::read_to_string(&path).unwrap_or_else(|e| panic!("{path}: {e}"))
    };
    let catalog: Vec<serde_json::Value> = serde_json::from_str(&read("catalog.json")).unwrap();
    let kinds: HashMap<String, String> = serde_json::from_str(&read("kinds.json")).unwrap();
    let mut entries: Vec<(&str, bool)> = catalog
        .iter()
        .map(|e| {
            let id = e["id"].as_str().expect("an exercise without an id");
            let timed = matches!(
                kinds.get(id).map(String::as_str),
                Some("Duration" | "DistanceDuration")
            );
            (id, timed)
        })
        .collect();
    entries.sort_unstable();
    let out = Path::new(&env::var("OUT_DIR").unwrap()).join("catalog.rs");
    fs::write(
        out,
        format!("static EXERCISES: &[(&str, bool)] = &{entries:?};\n"),
    )
    .unwrap();
}
