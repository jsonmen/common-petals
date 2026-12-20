#![recursion_limit = "256"]

use chryzantema_error::PetalError;
use chryzantema_proto::{PetalConfig, configuration};
use chryzantema_types::Types;
use extism_pdk::*;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

const NOTES_CACHE_FILE: &str = "digest_notes.json";

#[host_fn]
extern "ExtismHost" {
    fn http_get(url: String) -> String;
    fn read_cache_file(filename: String) -> String;
    fn write_cache_file(filename: String, file_content: String) -> String;
    fn request_approval(message: String) -> String;
    fn stream_init() -> String;
    fn stream_send(stream_id: String, json_value: String);
    fn stream_flush(stream_id: String);
}

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct DigestNote {
    pub url: String,
    pub excerpt: String,
}

#[derive(Deserialize)]
pub struct SaveDigestPayload {
    pub key: String,
    pub url: String,
    #[serde(default = "default_max_chars")]
    pub max_chars: usize,
    #[serde(default)]
    pub require_approval: bool,
}

fn default_max_chars() -> usize {
    4_000
}

#[derive(Deserialize)]
pub struct KeyPayload {
    pub key: String,
}

// --- Helpers -----------------------------------------------------------------

fn extract_value_payload<T: serde::de::DeserializeOwned>(
    payload: Types,
) -> Result<T, extism_pdk::Error> {
    match payload {
        Types::Value(value) => serde_json::from_value::<T>(value.clone())
            .map_err(|e| PetalError::payload_de(&value, e).into()),
        other => Err(PetalError::incorrect_dt(
            "Types::Value".to_string(),
            format!("Types::{:?}", other),
        )
        .into()),
    }
}

fn truncate_chars(text: &str, max_chars: usize) -> String {
    let mut out = String::new();
    for (count, ch) in text.chars().enumerate() {
        if count >= max_chars {
            out.push_str("\n\n[Truncated]");
            break;
        }
        out.push(ch);
    }
    out
}

fn load_notes() -> Result<BTreeMap<String, DigestNote>, extism_pdk::Error> {
    let raw = unsafe { read_cache_file(NOTES_CACHE_FILE.to_string())? };
    if raw.trim().is_empty() {
        return Ok(BTreeMap::new());
    }
    serde_json::from_str(&raw).map_err(|e| PetalError::json_de(&raw, e).into())
}

fn save_notes(notes: &BTreeMap<String, DigestNote>) -> Result<(), extism_pdk::Error> {
    let serialized =
        serde_json::to_string_pretty(notes).map_err(|e| PetalError::json_ser(notes, e))?;
    unsafe {
        let _ = write_cache_file(NOTES_CACHE_FILE.to_string(), serialized)?;
    }
    Ok(())
}

fn read_default_prefix() -> Result<String, extism_pdk::Error> {
    match config::get("digest_prefix")? {
        Some(raw) => serde_json::from_str::<String>(&raw).or_else(|_| Ok(raw)),
        None => Ok("Digest".to_string()),
    }
}

// --- Plugin Functions --------------------------------------------------------

/// Fetches a URL, converts HTML to text, optionally asks for approval,
/// persists the note in the cache file, and streams progress chunks.
#[plugin_fn]
pub fn save_digest(payload: Types) -> FnResult<Types> {
    let input: SaveDigestPayload = extract_value_payload(payload)?;
    if input.key.trim().is_empty() || input.url.trim().is_empty() {
        return Err(PetalError::custom("Both 'key' and 'url' must be non-empty").into());
    }

    if input.require_approval {
        let prompt = format!(
            "Approve fetching and caching '{}' from {}?",
            input.key, input.url
        );
        let decision = unsafe { request_approval(prompt)? };
        if decision.trim() != "y" {
            return Ok(Types::Value(serde_json::json!({
                "status": "cancelled",
                "key": input.key
            })));
        }
    }

    let stream_id = unsafe { stream_init()? };
    let prefix = read_default_prefix()?;

    let chunk_start = serde_json::to_string(&Types::Value(serde_json::json!({
        "stage": "fetching",
        "prefix": prefix,
        "url": input.url
    })))?;
    unsafe { stream_send(stream_id.clone(), chunk_start)? };

    let raw_html = unsafe { http_get(input.url.clone())? };
    let text = html2text::from_read(raw_html.as_bytes(), 100_000)
        .map_err(|e| PetalError::custom(&format!("HTML conversion failed: {:?}", e)))?;
    let excerpt = truncate_chars(&text, input.max_chars);

    let mut notes = load_notes()?;
    let note = DigestNote {
        url: input.url.clone(),
        excerpt,
    };
    notes.insert(input.key.clone(), note.clone());
    save_notes(&notes)?;

    let chunk_done = serde_json::to_string(&Types::Value(serde_json::json!({
        "stage": "saved",
        "key": input.key
    })))?;
    unsafe {
        stream_send(stream_id.clone(), chunk_done)?;
        stream_flush(stream_id)?;
    }

    Ok(Types::Value(
        serde_json::to_value(&note).map_err(|e| PetalError::json_ser(&note, e))?,
    ))
}

/// Reads a previously saved digest note from the host cache.
#[plugin_fn]
pub fn get_digest(payload: Types) -> FnResult<Types> {
    let input: KeyPayload = extract_value_payload(payload)?;
    let notes = load_notes()?;
    match notes.get(&input.key) {
        Some(note) => Ok(Types::Value(
            serde_json::to_value(note).map_err(|e| PetalError::json_ser(note, e))?,
        )),
        None => Err(PetalError::custom(&format!("Digest '{}' not found", input.key)).into()),
    }
}

/// Lists all cached digest keys.
#[plugin_fn]
pub fn list_digests(_payload: Types) -> FnResult<Types> {
    let notes = load_notes()?;
    let keys: Vec<&String> = notes.keys().collect();
    Ok(Types::Value(
        serde_json::to_value(&keys).map_err(|e| PetalError::json_ser(&keys, e))?,
    ))
}

/// Declares host-configurable settings for this petal.
#[plugin_fn]
pub fn config() -> FnResult<Json<PetalConfig>> {
    let cfg = configuration! {
        "digest_prefix" => ("Default label prefix for streamed digests", "Digest")
    };
    Ok(Json(cfg.ok_or_else(|| {
        PetalError::custom("Trouble with config creation")
    })?))
}

/// Declares the tool schemas exposed to the host/model.
#[plugin_fn]
pub fn metadata() -> FnResult<Vec<u8>> {
    let tools = serde_json::json!([
        {
            "type": "function",
            "function": {
                "name": "save_digest",
                "description": "Fetch a URL, extract readable text, optionally request approval, cache it, and stream progress.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "key": { "type": "string", "description": "Cache key for the digest" },
                        "url": { "type": "string", "description": "Target HTTP(S) URL" },
                        "max_chars": { "type": "integer", "description": "Maximum characters to keep" },
                        "require_approval": { "type": "boolean", "description": "Prompt user before fetching" }
                    },
                    "required": ["key", "url"],
                    "additionalProperties": false
                }
            }
        },
        {
            "type": "function",
            "function": {
                "name": "get_digest",
                "description": "Retrieve a cached digest by key.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "key": { "type": "string", "description": "Cache key for the digest" }
                    },
                    "required": ["key"],
                    "additionalProperties": false
                }
            }
        },
        {
            "type": "function",
            "function": {
                "name": "list_digests",
                "description": "List all cached digest keys.",
                "parameters": {
                    "type": "object",
                    "properties": {},
                    "required": [],
                    "additionalProperties": false
                }
            }
        }
    ]);

    let bytes = serde_json::to_vec(&tools).map_err(|e| PetalError::json_ser(&tools, e))?;
    Ok(bytes)
}
