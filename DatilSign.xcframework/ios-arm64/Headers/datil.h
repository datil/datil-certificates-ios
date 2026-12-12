/*
 * datil.h — Public C API for libdatil
 *
 * Thread-safe signing and verification library.
 * Config is JSON — easy to serialize from any language, extensible without
 * ABI breaks.
 */
#ifndef DATIL_H
#define DATIL_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ── Initialization (call once at startup) ─────────────────────────────────── */

/**
 * Initialize OpenSSL providers (default + legacy).
 * @param ossl_modules_hint  Path to ossl-modules directory, or NULL to auto-detect.
 * @return 0 on success, non-zero on failure.
 */
int datil_init(const char* ossl_modules_hint);

/**
 * Initialize the trusted CA store with built-in certificates compiled into
 * the library. This is the recommended way to initialize the store.
 * @return 0 on success, non-zero on failure.
 */
int datil_init_builtin_trusted_store(void);

/**
 * Initialize the trusted CA store from a directory of PEM/DER certificates.
 * @param ca_dir_path  Path to directory containing .pem/.cer/.crt files.
 * @return 0 on success, non-zero on failure.
 */
int datil_init_trusted_store(const char* ca_dir_path);

/**
 * Initialize the trusted CA store from in-memory DER/PEM certificates.
 * @param certs     Array of certificate data pointers.
 * @param cert_lens Array of certificate data lengths.
 * @param count     Number of certificates.
 * @return 0 on success, non-zero on failure.
 */
int datil_init_trusted_store_from_memory(
    const uint8_t* const* certs, const size_t* cert_lens, size_t count);

/* ── Sign result ───────────────────────────────────────────────────────────── */

typedef struct datil_sign_result datil_sign_result;

int         datil_sign_result_success(const datil_sign_result* r);
const char* datil_sign_result_error(const datil_sign_result* r);
const char* datil_sign_result_json(const datil_sign_result* r);
void        datil_free_sign_result(datil_sign_result* r);

/**
 * Sign a PDF (file-based). Config JSON fields:
 *   p12Path, p12Password, inputPdfPath, outputPdfPath,
 *   reason, location, contactInfo, subjectName,
 *   sigX, sigY, sigWidth, sigHeight, sigPage,
 *   stampFooterText, stampQrUrl,
 *   profile: { name, subFilter, digestAlgorithm, ... },
 *   tsa: { url, username, password, addNonce, certReq, hashAlgorithm }
 */
datil_sign_result* datil_sign(const char* config_json);

/**
 * Sign a PDF (memory-based, for mobile).
 * @param p12          PKCS#12 data.
 * @param p12_len      Length of P12 data.
 * @param p12_password Password for the P12.
 * @param pdf          Input PDF data.
 * @param pdf_len      Length of PDF data.
 * @param config_json  JSON config (same fields as datil_sign, minus file paths).
 * @param out_pdf      Output: pointer to signed PDF bytes (caller must free with datil_free_buffer).
 * @param out_pdf_len  Output: length of signed PDF.
 */
datil_sign_result* datil_sign_memory(
    const uint8_t* p12, size_t p12_len, const char* p12_password,
    const uint8_t* pdf, size_t pdf_len, const char* config_json,
    uint8_t** out_pdf, size_t* out_pdf_len);

/* ── Verify result ─────────────────────────────────────────────────────────── */

typedef struct datil_verify_result datil_verify_result;

int         datil_verify_result_success(const datil_verify_result* r);
const char* datil_verify_result_error(const datil_verify_result* r);
const char* datil_verify_result_json(const datil_verify_result* r);
void        datil_free_verify_result(datil_verify_result* r);

/** Verify all signatures in a PDF file. */
datil_verify_result* datil_verify(const char* pdf_path);

/** Verify all signatures in a PDF from memory. */
datil_verify_result* datil_verify_memory(const uint8_t* pdf, size_t pdf_len);

/* ── P12 inspection result ─────────────────────────────────────────────────── */

typedef struct datil_p12_info datil_p12_info;

int         datil_p12_info_success(const datil_p12_info* r);
const char* datil_p12_info_error(const datil_p12_info* r);
const char* datil_p12_info_json(const datil_p12_info* r);
void        datil_free_p12_info(datil_p12_info* r);

/** Inspect a PKCS#12 file, extracting certificate metadata as JSON. */
datil_p12_info* datil_inspect_p12(const char* p12_path, const char* password);

/** Inspect a PKCS#12 from memory. */
datil_p12_info* datil_inspect_p12_memory(
    const uint8_t* p12, size_t p12_len, const char* password);

/* ── PKI operations ────────────────────────────────────────────────────────── */

typedef struct datil_pki_result datil_pki_result;

int         datil_pki_result_success(const datil_pki_result* r);
const char* datil_pki_result_error(const datil_pki_result* r);
const char* datil_pki_result_json(const datil_pki_result* r);

/** Access binary data from a PKI result (DER, P12, etc.). */
const uint8_t* datil_pki_result_data(const datil_pki_result* r);
size_t         datil_pki_result_data_len(const datil_pki_result* r);

void datil_free_pki_result(datil_pki_result* r);

/** Validate a certificate path and supplied revocation evidence. The caller
 * owns roots_pem; chain_pem is untrusted. Input is a flat JSON string object
 * with certificate_pem, chain_pem, roots_pem, ocsp_base64 and crl_base64.
 * Evidence fields contain newline-separated DER base64 values. Result status
 * is verified, pending or rejected; successful execution is not a trust grant.
 */
datil_pki_result* datil_validate_certificate(const char* request_json);

/** Generate an RSA 2048-bit key pair. Returns DER + PEM in JSON. */
datil_pki_result* datil_generate_ec_keypair(void);

/**
 * Generate a PKCS#10 CSR.
 * @param private_key_der  DER-encoded private key.
 * @param private_key_len  Length of private key data.
 * @param subject_json     JSON: { "cn", "o", "ou", "c", "st", "l", "email" }
 */
datil_pki_result* datil_generate_csr(
    const uint8_t* private_key_der, size_t private_key_len,
    const char* subject_json);

/**
 * Generate a self-signed certificate (prototype/mock).
 * @param private_key_der  DER-encoded private key.
 * @param private_key_len  Length of private key data.
 * @param subject_json     JSON: { "cn", "o", "ou", "c", "st", "l", "email" }
 * @param validity_days    Certificate validity in days.
 */
datil_pki_result* datil_generate_self_signed_cert(
    const uint8_t* private_key_der, size_t private_key_len,
    const char* subject_json, int validity_days);

/**
 * Create a PKCS#12 (.p12) bundle.
 * @param private_key_der  DER-encoded private key.
 * @param private_key_len  Length of private key data.
 * @param cert_der         DER-encoded certificate.
 * @param cert_len         Length of certificate data.
 * @param password         Password for the P12.
 * @param friendly_name    Friendly name (alias) for the entry.
 */
datil_pki_result* datil_create_p12(
    const uint8_t* private_key_der, size_t private_key_len,
    const uint8_t* cert_der, size_t cert_len,
    const char* password, const char* friendly_name);

/** Package the issued leaf and PEM CA chain using the order's modern or compatible profile. */
datil_pki_result* datil_create_p12_with_chain(
    const uint8_t* private_key_der, size_t private_key_len,
    const uint8_t* cert_der, size_t cert_len, const char* password,
    const char* friendly_name, const char* profile, const char* chain_pem);

/* ── Built-in CA access ────────────────────────────────────────────────────── */

/**
 * Get the number of built-in CA certificates.
 */
size_t datil_builtin_ca_count(void);

/**
 * Get a built-in CA certificate by index as DER bytes.
 * @param index     Certificate index (0 to datil_builtin_ca_count()-1).
 * @param out_data  Output: pointer to DER data (valid for lifetime of library).
 * @param out_len   Output: length of DER data.
 * @return 0 on success, non-zero if index out of range.
 */
int datil_builtin_ca_get(size_t index, const uint8_t** out_data, size_t* out_len);

/* ── Tax-doc XML validation (EC SRI / PE SUNAT) ───────────────────────────── */

typedef struct datil_tax_validation datil_tax_validation;

int         datil_tax_validation_success(const datil_tax_validation* r);
const char* datil_tax_validation_error(const datil_tax_validation* r);
const char* datil_tax_validation_json(const datil_tax_validation* r);
void        datil_free_tax_validation(datil_tax_validation* r);

/**
 * Validate a tax-document XML payload (EC SRI factura/retención/etc. or
 * PE SUNAT UBL) end-to-end: parse, country/type/version detection, XSD
 * schema validation against the embedded SRI/SUNAT bundles, XAdES
 * signature verification (if a ds:Signature is present), and the
 * country-specific business-rule layer.
 *
 * Config JSON (all optional):
 *   {
 *     "require_signature": true|false,   // default false
 *     "require_rules":     true|false    // default true
 *   }
 *
 * The result JSON has shape:
 *   {
 *     "valid": bool,
 *     "parsed": bool,
 *     "document": { "country", "type", "version", "customization", "root_element", "namespace" },
 *     "schema":   { "ok", "resource", "errors": [...] },
 *     "signature": { "present", "integrity_ok", "chain_trusted", "cert_expired",
 *                    "signing_time", "signer": {...}, "errors": [...], "warnings": [...] },
 *     "rules":    { "ran", "ok", "errors": [...], "warnings": [...] }
 *   }
 */
datil_tax_validation* datil_tax_xml_validate(
    const uint8_t* xml, size_t xml_len, const char* config_json);

/* ── Buffer management ─────────────────────────────────────────────────────── */

/** Free a buffer allocated by datil_sign_memory. */
void datil_free_buffer(uint8_t* buf);

#ifdef __cplusplus
}
#endif

#endif /* DATIL_H */
