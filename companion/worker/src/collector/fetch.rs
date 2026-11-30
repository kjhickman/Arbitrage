//! Downloads that keep their body as the runtime's own buffer, so a house of tens of megabytes is
//! archived without passing through the Worker's memory, and copied in only to be read.

use worker::{
    Error, Fetch, Method, Request, Result,
    js_sys::{ArrayBuffer, Uint8Array},
    wasm_bindgen::JsCast,
    wasm_bindgen_futures::JsFuture,
};

pub struct Fetched {
    pub status: u16,
    pub last_modified: Option<String>,
    pub etag: Option<String>,
    response: web_sys::Response,
}

impl Fetched {
    pub async fn body(self) -> Result<ArrayBuffer> {
        JsFuture::from(self.response.array_buffer()?)
            .await?
            .dyn_into::<ArrayBuffer>()
            .map_err(|_| Error::RustError("a response body wasn't a buffer".to_owned()))
    }
}

/// A buffer's bytes, copied into the Worker's memory.
pub fn bytes(buffer: &ArrayBuffer) -> Vec<u8> {
    Uint8Array::new(buffer).to_vec()
}

pub async fn get(url: &str, headers: &[(&str, &str)]) -> Result<Fetched> {
    let mut request = Request::new(url, Method::Get)?;
    let request_headers = request.headers_mut()?;
    request_headers.set("User-Agent", "arbitrage-worker")?;
    for (name, value) in headers {
        request_headers.set(name, value)?;
    }

    let response = Fetch::Request(request).send().await?;
    let header = |name: &str| response.headers().get(name);
    Ok(Fetched {
        status: response.status_code(),
        last_modified: header("Last-Modified")?,
        etag: header("ETag")?,
        response: response.into(),
    })
}
