;; Discipline Registry Smart Contract
;; Stores verified disciplinary cases and outcomes with immutable audit trails

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-case-not-found (err u102))
(define-constant err-case-already-exists (err u103))
(define-constant err-invalid-severity (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-authority-not-found (err u106))
(define-constant err-already-authority (err u107))

;; Severity levels
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-major u3)
(define-constant severity-severe u4)

;; Case status
(define-constant status-pending u1)
(define-constant status-under-review u2)
(define-constant status-closed u3)
(define-constant status-appealed u4)

;; Data Variables
(define-data-var case-id-nonce uint u0)
(define-data-var total-cases uint u0)

;; Data Maps

(define-map authorities
  { authority: principal }
  {
    institution: (string-ascii 100),
    authorized-by: principal,
    authorization-block: uint,
    is-active: bool
  }
)

(define-map disciplinary-cases
  { case-id: uint }
  {
    student: principal,
    authority: principal,
    institution: (string-ascii 100),
    violation-type: (string-ascii 50),
    description: (string-ascii 500),
    severity: uint,
    status: uint,
    outcome: (string-ascii 500),
    created-block: uint,
    closed-block: uint,
    is-appealed: bool
  }
)

(define-map student-case-count
  { student: principal }
  { count: uint }
)

(define-map student-cases
  { student: principal, index: uint }
  { case-id: uint }
)

(define-map institution-case-count
  { institution: (string-ascii 100) }
  { count: uint }
)

(define-map case-notes
  { case-id: uint, note-index: uint }
  {
    author: principal,
    note: (string-ascii 500),
    timestamp: uint
  }
)

(define-map case-note-count
  { case-id: uint }
  { count: uint }
)

;; Read-only functions

(define-read-only (is-authority (address principal))
  (match (map-get? authorities { authority: address })
    auth (ok (get is-active auth))
    (ok false)
  )
)

(define-read-only (get-authority-info (address principal))
  (map-get? authorities { authority: address })
)

(define-read-only (get-case (case-id uint))
  (map-get? disciplinary-cases { case-id: case-id })
)

(define-read-only (get-student-case-count (student principal))
  (default-to { count: u0 } (map-get? student-case-count { student: student }))
)

(define-read-only (get-student-case-by-index (student principal) (index uint))
  (map-get? student-cases { student: student, index: index })
)

(define-read-only (get-institution-case-count (institution (string-ascii 100)))
  (default-to { count: u0 } (map-get? institution-case-count { institution: institution }))
)

(define-read-only (get-case-note (case-id uint) (note-index uint))
  (map-get? case-notes { case-id: case-id, note-index: note-index })
)

(define-read-only (get-case-note-count (case-id uint))
  (default-to { count: u0 } (map-get? case-note-count { case-id: case-id }))
)

(define-read-only (get-total-cases)
  (ok (var-get total-cases))
)

(define-read-only (get-current-case-nonce)
  (ok (var-get case-id-nonce))
)

;; Public functions

(define-public (add-authority (new-authority principal) (institution (string-ascii 100)))
  (begin
    ;; Only contract owner can add authorities
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Check if already an authority
    (asserts! (is-none (map-get? authorities { authority: new-authority })) err-already-authority)
    
    ;; Add authority
    (map-set authorities
      { authority: new-authority }
      {
        institution: institution,
        authorized-by: tx-sender,
        authorization-block: stacks-block-height,
        is-active: true
      }
    )
    
    (ok true)
  )
)

(define-public (revoke-authority (authority principal))
  (let
    (
      (auth-info (unwrap! (map-get? authorities { authority: authority }) err-authority-not-found))
    )
    ;; Only contract owner can revoke
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Deactivate authority
    (map-set authorities
      { authority: authority }
      (merge auth-info { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (create-case
  (student principal)
  (violation-type (string-ascii 50))
  (description (string-ascii 500))
  (severity uint)
  (institution (string-ascii 100))
)
  (let
    (
      (new-case-id (var-get case-id-nonce))
      (student-count (get count (get-student-case-count student)))
      (institution-count (get count (get-institution-case-count institution)))
      (auth-info (unwrap! (map-get? authorities { authority: tx-sender }) err-not-authorized))
    )
    ;; Verify authority is active
    (asserts! (get is-active auth-info) err-not-authorized)
    
    ;; Validate severity
    (asserts! 
      (or 
        (is-eq severity severity-minor)
        (or (is-eq severity severity-moderate)
          (or (is-eq severity severity-major) (is-eq severity severity-severe))
        )
      )
      err-invalid-severity
    )
    
    ;; Create case record
    (map-set disciplinary-cases
      { case-id: new-case-id }
      {
        student: student,
        authority: tx-sender,
        institution: institution,
        violation-type: violation-type,
        description: description,
        severity: severity,
        status: status-pending,
        outcome: "",
        created-block: stacks-block-height,
        closed-block: u0,
        is-appealed: false
      }
    )
    
    ;; Update student mappings
    (map-set student-cases
      { student: student, index: student-count }
      { case-id: new-case-id }
    )
    
    (map-set student-case-count
      { student: student }
      { count: (+ student-count u1) }
    )
    
    ;; Update institution count
    (map-set institution-case-count
      { institution: institution }
      { count: (+ institution-count u1) }
    )
    
    ;; Initialize note count
    (map-set case-note-count
      { case-id: new-case-id }
      { count: u0 }
    )
    
    ;; Update counters
    (var-set case-id-nonce (+ new-case-id u1))
    (var-set total-cases (+ (var-get total-cases) u1))
    
    (ok new-case-id)
  )
)

(define-public (update-case-status (case-id uint) (new-status uint))
  (let
    (
      (case-info (unwrap! (map-get? disciplinary-cases { case-id: case-id }) err-case-not-found))
    )
    ;; Verify authority
    (asserts! 
      (or 
        (is-eq tx-sender (get authority case-info))
        (is-eq tx-sender contract-owner)
      )
      err-not-authorized
    )
    
    ;; Validate status
    (asserts! 
      (or 
        (is-eq new-status status-pending)
        (or (is-eq new-status status-under-review)
          (or (is-eq new-status status-closed) (is-eq new-status status-appealed))
        )
      )
      err-invalid-status
    )
    
    ;; Update status
    (map-set disciplinary-cases
      { case-id: case-id }
      (merge case-info { status: new-status })
    )
    
    (ok true)
  )
)

(define-public (close-case (case-id uint) (outcome (string-ascii 500)))
  (let
    (
      (case-info (unwrap! (map-get? disciplinary-cases { case-id: case-id }) err-case-not-found))
    )
    ;; Verify authority
    (asserts! 
      (or 
        (is-eq tx-sender (get authority case-info))
        (is-eq tx-sender contract-owner)
      )
      err-not-authorized
    )
    
    ;; Update case
    (map-set disciplinary-cases
      { case-id: case-id }
      (merge case-info {
        status: status-closed,
        outcome: outcome,
        closed-block: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (mark-as-appealed (case-id uint))
  (let
    (
      (case-info (unwrap! (map-get? disciplinary-cases { case-id: case-id }) err-case-not-found))
    )
    ;; Student or authority can mark as appealed
    (asserts! 
      (or 
        (is-eq tx-sender (get student case-info))
        (or (is-eq tx-sender (get authority case-info))
          (is-eq tx-sender contract-owner)
        )
      )
      err-not-authorized
    )
    
    ;; Update appeal status
    (map-set disciplinary-cases
      { case-id: case-id }
      (merge case-info {
        is-appealed: true,
        status: status-appealed
      })
    )
    
    (ok true)
  )
)

(define-public (add-case-note (case-id uint) (note (string-ascii 500)))
  (let
    (
      (case-info (unwrap! (map-get? disciplinary-cases { case-id: case-id }) err-case-not-found))
      (note-count (get count (get-case-note-count case-id)))
      (auth-info (map-get? authorities { authority: tx-sender }))
    )
    ;; Verify authorization (must be authority or case owner)
    (asserts! 
      (or 
        (is-some auth-info)
        (is-eq tx-sender (get student case-info))
      )
      err-not-authorized
    )
    
    ;; Add note
    (map-set case-notes
      { case-id: case-id, note-index: note-count }
      {
        author: tx-sender,
        note: note,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update note count
    (map-set case-note-count
      { case-id: case-id }
      { count: (+ note-count u1) }
    )
    
    (ok true)
  )
)

;; title: discipline-registry
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

