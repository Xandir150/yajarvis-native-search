//! Client-only equivalent of wreq-util's Chrome 146 profile for reading web pages.
//! Keep the reference profile in tests so its Brotli encoder stays out of the plugin.

use std::io;
use wreq::{
    Emulation, Group,
    header::{HeaderMap, HeaderValue},
    http2::{Http2Options, PseudoId, PseudoOrder, SettingsOrder, StreamDependency, StreamId},
    tls::{
        AlpsProtocol, TlsOptions, TlsVersion,
        compress::{CertificateCompressionAlgorithm, CertificateCompressor, Codec},
    },
};

#[derive(Debug)]
struct ServerCertificates;

impl CertificateCompressor for ServerCertificates {
    fn algorithm(&self) -> CertificateCompressionAlgorithm {
        CertificateCompressionAlgorithm::BROTLI
    }

    fn decompress(&self) -> Codec {
        Codec::Pointer(|input, output| {
            io::copy(
                &mut brotli_decompressor::Decompressor::new(input, 4096),
                output,
            )?;
            Ok(())
        })
    }

    fn compress(&self) -> Codec {
        // wreq requires both callbacks. This client never sends a client certificate.
        Codec::Pointer(|_, _| Err(io::ErrorKind::Unsupported.into()))
    }
}

fn tls() -> TlsOptions {
    const DECODERS: &[&dyn CertificateCompressor] = &[&ServerCertificates];
    TlsOptions::builder()
        .min_tls_version(TlsVersion::TLS_1_2)
        .max_tls_version(TlsVersion::TLS_1_3)
        .curves_list("X25519MLKEM768:X25519:P-256:P-384")
        .sigalgs_list(concat!(
            "ecdsa_secp256r1_sha256:rsa_pss_rsae_sha256:rsa_pkcs1_sha256:",
            "ecdsa_secp384r1_sha384:rsa_pss_rsae_sha384:rsa_pkcs1_sha384:",
            "rsa_pss_rsae_sha512:rsa_pkcs1_sha512"
        ))
        .cipher_list(concat!(
            "TLS_AES_128_GCM_SHA256:TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:",
            "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256:TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256:",
            "TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384:TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384:",
            "TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256:TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256:",
            "TLS_ECDHE_RSA_WITH_AES_128_CBC_SHA:TLS_ECDHE_RSA_WITH_AES_256_CBC_SHA:",
            "TLS_RSA_WITH_AES_128_GCM_SHA256:TLS_RSA_WITH_AES_256_GCM_SHA384:",
            "TLS_RSA_WITH_AES_128_CBC_SHA:TLS_RSA_WITH_AES_256_CBC_SHA"
        ))
        .certificate_compressors(DECODERS)
        .alps_protocols([AlpsProtocol::HTTP2])
        .alps_use_new_codepoint(true)
        .pre_shared_key(true)
        .enable_ech_grease(true)
        .permute_extensions(true)
        .grease_enabled(true)
        .enable_ocsp_stapling(true)
        .enable_signed_cert_timestamps(true)
        .aes_hw_override(true)
        .build()
}

fn http2() -> Http2Options {
    let order = PseudoOrder::builder()
        .extend([
            PseudoId::Method,
            PseudoId::Authority,
            PseudoId::Scheme,
            PseudoId::Path,
        ])
        .build();
    Http2Options::builder()
        .initial_connection_window_size(15 * 1024 * 1024)
        .initial_window_size(6 * 1024 * 1024)
        .header_table_size(65536)
        .max_header_list_size(262144)
        .enable_push(false)
        .headers_pseudo_order(order)
        .headers_stream_dependency(StreamDependency::new(StreamId::zero(), 219, true))
        .settings_order(SettingsOrder::builder().build())
        .build()
}

pub(super) fn chrome146() -> Emulation {
    let mut headers = HeaderMap::new();
    for (name, value) in [
        (
            "sec-ch-ua",
            r#""Chromium";v="146", "Not-A.Brand";v="24", "Google Chrome";v="146""#,
        ),
        ("sec-ch-ua-mobile", "?0"),
        ("sec-ch-ua-platform", r#""macOS""#),
        ("upgrade-insecure-requests", "1"),
        (
            "user-agent",
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36",
        ),
        (
            "accept",
            "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7",
        ),
        ("sec-fetch-site", "none"),
        ("sec-fetch-mode", "navigate"),
        ("sec-fetch-user", "?1"),
        ("sec-fetch-dest", "document"),
        ("accept-language", "en-US,en;q=0.9"),
        ("priority", "u=0, i"),
    ] {
        headers.insert(name, HeaderValue::from_static(value));
    }
    Emulation::builder()
        .headers(headers)
        .tls_options(tls())
        .http2_options(http2())
        // Chrome 146 shares the connection group introduced in Chrome 132.
        .build(Group::new("v132"))
}

#[test]
fn decodes_brotli_from_the_reference_codec() {
    use wreq_util::emulate::compress::BrotliCompressor;
    let Codec::Pointer(encode) = BrotliCompressor.compress() else {
        panic!("expected the reference Brotli encoder");
    };
    let Codec::Pointer(decode) = ServerCertificates.decompress() else {
        panic!("expected the client Brotli decoder");
    };
    let original = b"server certificate chain".repeat(300);
    let mut compressed = Vec::new();
    encode(&original, &mut compressed).unwrap();
    let mut decoded = Vec::new();
    decode(&compressed, &mut decoded).unwrap();
    assert_eq!(decoded, original);
    assert!(decode(&compressed[..1], &mut Vec::new()).is_err());
}

#[test]
fn matches_reference_browser_profile() {
    use wreq::IntoEmulation;
    let mut reference = wreq_util::Profile::Chrome146.into_emulation();
    let mut actual = chrome146();
    for profile in [&mut reference, &mut actual] {
        let codecs = profile
            .tls_options
            .as_mut()
            .unwrap()
            .certificate_compressors
            .take()
            .unwrap();
        assert_eq!(codecs.len(), 1);
        assert_eq!(
            codecs[0].algorithm(),
            CertificateCompressionAlgorithm::BROTLI
        );
    }
    // wreq does not implement PartialEq. Compare all options including header order.
    assert_eq!(format!("{actual:#?}"), format!("{reference:#?}"));
}
