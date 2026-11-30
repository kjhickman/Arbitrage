//! The R2 bucket: raw documents archived as gzip, and each market's files as JSON.

use serde::{Serialize, de::DeserializeOwned};
use worker::{
    Bucket, Error, Result,
    js_sys::{self, ArrayBuffer, Uint8Array},
    wasm_bindgen::{JsCast, JsValue},
    wasm_bindgen_futures::JsFuture,
};

/// Stores a document exactly as received, compressed by the runtime's own gzip.
pub async fn archive(bucket: &Bucket, key: String, body: &ArrayBuffer) -> Result<()> {
    bucket.put(key, gzip(body).await?).execute().await?;
    Ok(())
}

async fn gzip(body: &ArrayBuffer) -> Result<Vec<u8>> {
    let stream = web_sys::Response::new_with_opt_buffer_source(Some(body))?
        .body()
        .ok_or_else(|| Error::RustError("a document had no body to archive".to_owned()))?;
    // web-sys binds `CompressionStream` only as an unstable API, so it's built by name. Its
    // `readable` and `writable` are the pair `pipeThrough` takes.
    let constructor =
        js_sys::Reflect::get(&js_sys::global(), &JsValue::from_str("CompressionStream"))?
            .dyn_into::<js_sys::Function>()?;
    let gzip = js_sys::Reflect::construct(
        &constructor,
        &js_sys::Array::of1(&JsValue::from_str("gzip")),
    )?;
    let compressed = stream.pipe_through(gzip.unchecked_ref::<web_sys::ReadableWritablePair>());
    let buffer = JsFuture::from(
        web_sys::Response::new_with_opt_readable_stream(Some(&compressed))?.array_buffer()?,
    )
    .await?;
    Ok(Uint8Array::new(&buffer).to_vec())
}

pub async fn read_json<T: DeserializeOwned>(bucket: &Bucket, key: &str) -> Result<Option<T>> {
    let Some(object) = bucket.get(key).execute().await? else {
        return Ok(None);
    };
    let Some(body) = object.body() else {
        return Ok(None);
    };
    Ok(Some(serde_json::from_slice(&body.bytes().await?)?))
}

pub async fn write_json(bucket: &Bucket, key: String, value: &impl Serialize) -> Result<()> {
    bucket
        .put(key, serde_json::to_vec(value)?)
        .execute()
        .await?;
    Ok(())
}
