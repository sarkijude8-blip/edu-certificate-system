;; Educational Certificate System
;; A blockchain-based platform for issuing and verifying academic credentials

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-not-registered (err u103))
(define-constant err-certificate-not-found (err u104))
(define-constant err-not-certificate-owner (err u105))
(define-constant err-certificate-revoked (err u106))
(define-constant err-certificate-expired (err u107))
(define-constant err-invalid-issuer (err u108))
(define-constant err-cannot-transfer-revoked (err u109))
(define-constant err-invalid-gpa (err u110))
(define-constant err-invalid-dates (err u111))
(define-constant err-empty-string (err u112))
(define-constant err-already-revoked (err u113))

;; Data Variables
(define-data-var certificate-counter uint u0)
(define-data-var university-counter uint u0)
(define-data-var total-revoked uint u0)
(define-data-var system-paused bool false)

;; Data Maps

;; University/Issuer Registry
(define-map universities
  { university-id: uint }
  {
    principal: principal,
    name: (string-ascii 100),
    country: (string-ascii 50),
    registration-date: uint,
    active: bool,
    total-issued: uint
  }
)

(define-map university-principals
  { principal: principal }
  { university-id: uint }
)

;; Certificate Data
(define-map certificates
  { certificate-id: uint }
  {
    owner: principal,
    issuer-id: uint,
    student-name: (string-utf8 100),
    degree-type: (string-ascii 50),
    major: (string-utf8 100),
    issue-date: uint,
    expiration-date: uint,
    gpa: uint,
    honors: (string-ascii 30),
    revoked: bool,
    revocation-date: (optional uint),
    revocation-reason: (optional (string-utf8 200))
  }
)

(define-map certificate-ownership
  { certificate-id: uint }
  { owner: principal }
)

(define-map owner-certificates
  { owner: principal, certificate-id: uint }
  { owned: bool }
)

(define-map certificate-metadata
  { certificate-id: uint }
  {
    institution-signature: (string-ascii 64),
    ipfs-hash: (optional (string-ascii 64)),
    verification-count: uint,
    last-verified: (optional uint),
    transfer-count: uint
  }
)

;; Private Functions

(define-private (is-valid-gpa (gpa uint))
  (and (>= gpa u0) (<= gpa u400))
)

(define-private (is-valid-string (str (string-utf8 100)))
  (> (len str) u0)
)

(define-private (is-valid-long-string (str (string-utf8 200)))
  (> (len str) u0)
)

(define-private (is-valid-ascii-string (str (string-ascii 100)))
  (> (len str) u0)
)

(define-private (is-certificate-expired (certificate-id uint) (current-height uint))
  (match (map-get? certificates { certificate-id: certificate-id })
    cert (> current-height (get expiration-date cert))
    false
  )
)

;; Read-Only Functions

(define-read-only (get-certificate-info (certificate-id uint))
  (map-get? certificates { certificate-id: certificate-id })
)

(define-read-only (get-certificate-owner (certificate-id uint))
  (map-get? certificate-ownership { certificate-id: certificate-id })
)

(define-read-only (get-university-info (university-id uint))
  (map-get? universities { university-id: university-id })
)

(define-read-only (get-university-by-principal (principal-addr principal))
  (map-get? university-principals { principal: principal-addr })
)

(define-read-only (get-total-certificates)
  (ok (var-get certificate-counter))
)

(define-read-only (get-total-universities)
  (ok (var-get university-counter))
)

(define-read-only (get-total-revoked)
  (ok (var-get total-revoked))
)

(define-read-only (is-university-registered (principal-addr principal))
  (is-some (map-get? university-principals { principal: principal-addr }))
)

(define-read-only (is-certificate-valid (certificate-id uint))
  (ok (match (map-get? certificates { certificate-id: certificate-id })
    cert (and 
      (not (get revoked cert))
      (<= stacks-block-height (get expiration-date cert))
    )
    false
  ))
)

(define-read-only (get-certificate-metadata (certificate-id uint))
  (map-get? certificate-metadata { certificate-id: certificate-id })
)

(define-read-only (owns-certificate (owner principal) (certificate-id uint))
  (match (map-get? owner-certificates { owner: owner, certificate-id: certificate-id })
    record (get owned record)
    false
  )
)

(define-read-only (is-system-paused)
  (ok (var-get system-paused))
)

;; Public Functions

;; University Registration
(define-public (register-university (name (string-ascii 100)) (country (string-ascii 50)))
  (let
    (
      (caller tx-sender)
      (new-id (+ (var-get university-counter) u1))
    )
    (asserts! (not (var-get system-paused)) err-not-authorized)
    (asserts! (is-valid-ascii-string name) err-empty-string)
    (asserts! (is-valid-ascii-string country) err-empty-string)
    (asserts! (not (is-university-registered caller)) err-already-registered)
    
    (map-set universities
      { university-id: new-id }
      {
        principal: caller,
        name: name,
        country: country,
        registration-date: stacks-block-height,
        active: true,
        total-issued: u0
      }
    )
    
    (map-set university-principals
      { principal: caller }
      { university-id: new-id }
    )
    
    (var-set university-counter new-id)
    (ok new-id)
  )
)

;; Issue Certificate
(define-public (issue-certificate
  (student-address principal)
  (student-name (string-utf8 100))
  (degree-type (string-ascii 50))
  (major (string-utf8 100))
  (expiration-date uint)
  (gpa uint)
  (honors (string-ascii 30))
  (signature (string-ascii 64))
)
  (let
    (
      (caller tx-sender)
      (new-cert-id (+ (var-get certificate-counter) u1))
      (issuer-data (unwrap! (map-get? university-principals { principal: caller }) err-not-registered))
      (issuer-id (get university-id issuer-data))
      (university (unwrap! (map-get? universities { university-id: issuer-id }) err-invalid-issuer))
    )
    (asserts! (not (var-get system-paused)) err-not-authorized)
    (asserts! (get active university) err-not-authorized)
    (asserts! (is-valid-string student-name) err-empty-string)
    (asserts! (is-valid-ascii-string degree-type) err-empty-string)
    (asserts! (is-valid-string major) err-empty-string)
    (asserts! (is-valid-gpa gpa) err-invalid-gpa)
    (asserts! (> expiration-date stacks-block-height) err-invalid-dates)
    
    (map-set certificates
      { certificate-id: new-cert-id }
      {
        owner: student-address,
        issuer-id: issuer-id,
        student-name: student-name,
        degree-type: degree-type,
        major: major,
        issue-date: stacks-block-height,
        expiration-date: expiration-date,
        gpa: gpa,
        honors: honors,
        revoked: false,
        revocation-date: none,
        revocation-reason: none
      }
    )
    
    (map-set certificate-ownership
      { certificate-id: new-cert-id }
      { owner: student-address }
    )
    
    (map-set owner-certificates
      { owner: student-address, certificate-id: new-cert-id }
      { owned: true }
    )
    
    (map-set certificate-metadata
      { certificate-id: new-cert-id }
      {
        institution-signature: signature,
        ipfs-hash: none,
        verification-count: u0,
        last-verified: none,
        transfer-count: u0
      }
    )
    
    (map-set universities
      { university-id: issuer-id }
      (merge university { total-issued: (+ (get total-issued university) u1) })
    )
    
    (var-set certificate-counter new-cert-id)
    (ok new-cert-id)
  )
)

;; Transfer Certificate
(define-public (transfer-certificate (certificate-id uint) (new-owner principal))
  (let
    (
      (caller tx-sender)
      (cert (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-certificate-not-found))
      (ownership (unwrap! (map-get? certificate-ownership { certificate-id: certificate-id }) err-certificate-not-found))
      (metadata (unwrap! (map-get? certificate-metadata { certificate-id: certificate-id }) err-certificate-not-found))
    )
    (asserts! (not (var-get system-paused)) err-not-authorized)
    (asserts! (is-eq caller (get owner ownership)) err-not-certificate-owner)
    (asserts! (not (get revoked cert)) err-cannot-transfer-revoked)
    (asserts! (not (is-certificate-expired certificate-id stacks-block-height)) err-certificate-expired)
    
    (map-set certificate-ownership
      { certificate-id: certificate-id }
      { owner: new-owner }
    )
    
    (map-set certificates
      { certificate-id: certificate-id }
      (merge cert { owner: new-owner })
    )
    
    (map-set owner-certificates
      { owner: caller, certificate-id: certificate-id }
      { owned: false }
    )
    
    (map-set owner-certificates
      { owner: new-owner, certificate-id: certificate-id }
      { owned: true }
    )
    
    (map-set certificate-metadata
      { certificate-id: certificate-id }
      (merge metadata { transfer-count: (+ (get transfer-count metadata) u1) })
    )
    
    (ok true)
  )
)

;; Revoke Certificate
(define-public (revoke-certificate (certificate-id uint) (reason (string-utf8 200)))
  (let
    (
      (caller tx-sender)
      (cert (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-certificate-not-found))
      (issuer-data (unwrap! (map-get? university-principals { principal: caller }) err-not-registered))
      (issuer-id (get university-id issuer-data))
    )
    (asserts! (not (var-get system-paused)) err-not-authorized)
    (asserts! (is-eq issuer-id (get issuer-id cert)) err-not-authorized)
    (asserts! (not (get revoked cert)) err-already-revoked)
    (asserts! (is-valid-long-string reason) err-empty-string)
    
    (map-set certificates
      { certificate-id: certificate-id }
      (merge cert {
        revoked: true,
        revocation-date: (some stacks-block-height),
        revocation-reason: (some reason)
      })
    )
    
    (var-set total-revoked (+ (var-get total-revoked) u1))
    (ok true)
  )
)

;; Verify Certificate
(define-public (verify-certificate (certificate-id uint))
  (let
    (
      (cert (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-certificate-not-found))
      (metadata (unwrap! (map-get? certificate-metadata { certificate-id: certificate-id }) err-certificate-not-found))
    )
    (map-set certificate-metadata
      { certificate-id: certificate-id }
      (merge metadata {
        verification-count: (+ (get verification-count metadata) u1),
        last-verified: (some stacks-block-height)
      })
    )
    
    (ok {
      valid: (and (not (get revoked cert)) (<= stacks-block-height (get expiration-date cert))),
      revoked: (get revoked cert),
      expired: (> stacks-block-height (get expiration-date cert))
    })
  )
)

;; Add IPFS Hash
(define-public (add-ipfs-hash (certificate-id uint) (ipfs-hash (string-ascii 64)))
  (let
    (
      (caller tx-sender)
      (cert (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-certificate-not-found))
      (issuer-data (unwrap! (map-get? university-principals { principal: caller }) err-not-registered))
      (issuer-id (get university-id issuer-data))
      (metadata (unwrap! (map-get? certificate-metadata { certificate-id: certificate-id }) err-certificate-not-found))
    )
    (asserts! (is-eq issuer-id (get issuer-id cert)) err-not-authorized)
    (asserts! (is-valid-ascii-string ipfs-hash) err-empty-string)
    
    (map-set certificate-metadata
      { certificate-id: certificate-id }
      (merge metadata { ipfs-hash: (some ipfs-hash) })
    )
    
    (ok true)
  )
)

;; Deactivate University
(define-public (deactivate-university (university-id uint))
  (let
    (
      (university (unwrap! (map-get? universities { university-id: university-id }) err-not-registered))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get active university) err-not-authorized)
    
    (map-set universities
      { university-id: university-id }
      (merge university { active: false })
    )
    
    (ok true)
  )
)

;; Reactivate University
(define-public (reactivate-university (university-id uint))
  (let
    (
      (university (unwrap! (map-get? universities { university-id: university-id }) err-not-registered))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get active university)) err-not-authorized)
    
    (map-set universities
      { university-id: university-id }
      (merge university { active: true })
    )
    
    (ok true)
  )
)

;; Pause System
(define-public (pause-system)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (var-get system-paused)) err-not-authorized)
    (var-set system-paused true)
    (ok true)
  )
)

;; Unpause System
(define-public (unpause-system)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (var-get system-paused) err-not-authorized)
    (var-set system-paused false)
    (ok true)
  )
)


