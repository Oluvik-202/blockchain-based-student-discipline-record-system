;; Appeal Verification Contract
;; Handles appeals and ensures due process through verifiable logs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-appeal-not-found (err u202))
(define-constant err-appeal-already-exists (err u203))
(define-constant err-invalid-status (err u204))
(define-constant err-evidence-not-found (err u205))
(define-constant err-reviewer-not-assigned (err u206))
(define-constant err-already-decided (err u207))
(define-constant err-invalid-decision (err u208))

;; Appeal status
(define-constant status-submitted u1)
(define-constant status-under-review u2)
(define-constant status-evidence-review u3)
(define-constant status-decided u4)
(define-constant status-closed u5)

;; Appeal decisions
(define-constant decision-pending u0)
(define-constant decision-upheld u1)
(define-constant decision-overturned u2)
(define-constant decision-modified u3)

;; Data Variables
(define-data-var appeal-id-nonce uint u0)
(define-data-var total-appeals uint u0)
(define-data-var total-upheld uint u0)
(define-data-var total-overturned uint u0)

;; Data Maps

(define-map appeals
  { appeal-id: uint }
  {
    case-id: uint,
    appellant: principal,
    reason: (string-ascii 500),
    status: uint,
    decision: uint,
    decision-reason: (string-ascii 500),
    submitted-block: uint,
    decided-block: uint,
    reviewer: (optional principal)
  }
)

(define-map appeal-evidence
  { appeal-id: uint, evidence-index: uint }
  {
    submitter: principal,
    evidence-type: (string-ascii 50),
    description: (string-ascii 500),
    timestamp: uint
  }
)

(define-map appeal-evidence-count
  { appeal-id: uint }
  { count: uint }
)

(define-map case-appeal-mapping
  { case-id: uint }
  { appeal-id: uint }
)

(define-map appellant-appeals
  { appellant: principal, index: uint }
  { appeal-id: uint }
)

(define-map appellant-appeal-count
  { appellant: principal }
  { count: uint }
)

(define-map reviewers
  { reviewer: principal }
  {
    assigned-by: principal,
    active-appeals: uint,
    total-reviews: uint,
    is-active: bool
  }
)

(define-map appeal-activity-log
  { appeal-id: uint, log-index: uint }
  {
    actor: principal,
    action: (string-ascii 100),
    timestamp: uint
  }
)

(define-map appeal-log-count
  { appeal-id: uint }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-appeal (appeal-id uint))
  (map-get? appeals { appeal-id: appeal-id })
)

(define-read-only (get-appeal-by-case (case-id uint))
  (match (map-get? case-appeal-mapping { case-id: case-id })
    mapping (get-appeal (get appeal-id mapping))
    none
  )
)

(define-read-only (get-evidence (appeal-id uint) (evidence-index uint))
  (map-get? appeal-evidence { appeal-id: appeal-id, evidence-index: evidence-index })
)

(define-read-only (get-evidence-count (appeal-id uint))
  (default-to { count: u0 } (map-get? appeal-evidence-count { appeal-id: appeal-id }))
)

(define-read-only (get-appellant-appeal-count (appellant principal))
  (default-to { count: u0 } (map-get? appellant-appeal-count { appellant: appellant }))
)

(define-read-only (get-appellant-appeal-by-index (appellant principal) (index uint))
  (map-get? appellant-appeals { appellant: appellant, index: index })
)

(define-read-only (is-reviewer (address principal))
  (match (map-get? reviewers { reviewer: address })
    reviewer-info (ok (get is-active reviewer-info))
    (ok false)
  )
)

(define-read-only (get-reviewer-info (reviewer principal))
  (map-get? reviewers { reviewer: reviewer })
)

(define-read-only (get-activity-log (appeal-id uint) (log-index uint))
  (map-get? appeal-activity-log { appeal-id: appeal-id, log-index: log-index })
)

(define-read-only (get-activity-log-count (appeal-id uint))
  (default-to { count: u0 } (map-get? appeal-log-count { appeal-id: appeal-id }))
)

(define-read-only (get-appeal-statistics)
  (ok {
    total: (var-get total-appeals),
    upheld: (var-get total-upheld),
    overturned: (var-get total-overturned)
  })
)

;; Public functions

(define-public (add-reviewer (new-reviewer principal))
  (begin
    ;; Only contract owner can add reviewers
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Add reviewer
    (map-set reviewers
      { reviewer: new-reviewer }
      {
        assigned-by: tx-sender,
        active-appeals: u0,
        total-reviews: u0,
        is-active: true
      }
    )
    
    (ok true)
  )
)

(define-public (submit-appeal (case-id uint) (reason (string-ascii 500)))
  (let
    (
      (new-appeal-id (var-get appeal-id-nonce))
      (appellant-count (get count (get-appellant-appeal-count tx-sender)))
    )
    ;; Check if appeal already exists for this case
    (asserts! (is-none (map-get? case-appeal-mapping { case-id: case-id })) err-appeal-already-exists)
    
    ;; Create appeal
    (map-set appeals
      { appeal-id: new-appeal-id }
      {
        case-id: case-id,
        appellant: tx-sender,
        reason: reason,
        status: status-submitted,
        decision: decision-pending,
        decision-reason: "",
        submitted-block: stacks-block-height,
        decided-block: u0,
        reviewer: none
      }
    )
    
    ;; Map case to appeal
    (map-set case-appeal-mapping
      { case-id: case-id }
      { appeal-id: new-appeal-id }
    )
    
    ;; Update appellant mappings
    (map-set appellant-appeals
      { appellant: tx-sender, index: appellant-count }
      { appeal-id: new-appeal-id }
    )
    
    (map-set appellant-appeal-count
      { appellant: tx-sender }
      { count: (+ appellant-count u1) }
    )
    
    ;; Initialize evidence count
    (map-set appeal-evidence-count
      { appeal-id: new-appeal-id }
      { count: u0 }
    )
    
    ;; Initialize activity log
    (map-set appeal-log-count
      { appeal-id: new-appeal-id }
      { count: u0 }
    )
    
    ;; Log activity
    (unwrap-panic (log-activity new-appeal-id "Appeal submitted"))
    
    ;; Update counters
    (var-set appeal-id-nonce (+ new-appeal-id u1))
    (var-set total-appeals (+ (var-get total-appeals) u1))
    
    (ok new-appeal-id)
  )
)

(define-public (assign-reviewer (appeal-id uint) (reviewer principal))
  (let
    (
      (appeal-info (unwrap! (map-get? appeals { appeal-id: appeal-id }) err-appeal-not-found))
      (reviewer-info (unwrap! (map-get? reviewers { reviewer: reviewer }) err-reviewer-not-assigned))
    )
    ;; Only contract owner can assign reviewers
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Verify reviewer is active
    (asserts! (get is-active reviewer-info) err-not-authorized)
    
    ;; Update appeal
    (map-set appeals
      { appeal-id: appeal-id }
      (merge appeal-info {
        reviewer: (some reviewer),
        status: status-under-review
      })
    )
    
    ;; Update reviewer stats
    (map-set reviewers
      { reviewer: reviewer }
      (merge reviewer-info {
        active-appeals: (+ (get active-appeals reviewer-info) u1)
      })
    )
    
    ;; Log activity
    (unwrap-panic (log-activity appeal-id "Reviewer assigned"))
    
    (ok true)
  )
)

(define-public (submit-evidence 
  (appeal-id uint)
  (evidence-type (string-ascii 50))
  (description (string-ascii 500))
)
  (let
    (
      (appeal-info (unwrap! (map-get? appeals { appeal-id: appeal-id }) err-appeal-not-found))
      (evidence-count (get count (get-evidence-count appeal-id)))
    )
    ;; Only appellant can submit evidence
    (asserts! (is-eq tx-sender (get appellant appeal-info)) err-not-authorized)
    
    ;; Add evidence
    (map-set appeal-evidence
      { appeal-id: appeal-id, evidence-index: evidence-count }
      {
        submitter: tx-sender,
        evidence-type: evidence-type,
        description: description,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update evidence count
    (map-set appeal-evidence-count
      { appeal-id: appeal-id }
      { count: (+ evidence-count u1) }
    )
    
    ;; Update appeal status if not already in evidence review
    (if (is-eq (get status appeal-info) status-under-review)
      (map-set appeals
        { appeal-id: appeal-id }
        (merge appeal-info { status: status-evidence-review })
      )
      true
    )
    
    ;; Log activity
    (unwrap-panic (log-activity appeal-id "Evidence submitted"))
    
    (ok true)
  )
)

(define-public (decide-appeal 
  (appeal-id uint)
  (decision uint)
  (decision-reason (string-ascii 500))
)
  (let
    (
      (appeal-info (unwrap! (map-get? appeals { appeal-id: appeal-id }) err-appeal-not-found))
      (reviewer-opt (get reviewer appeal-info))
    )
    ;; Verify reviewer is assigned and is the caller
    (asserts! (is-some reviewer-opt) err-reviewer-not-assigned)
    (asserts! (is-eq tx-sender (unwrap-panic reviewer-opt)) err-not-authorized)
    
    ;; Verify not already decided
    (asserts! (is-eq (get decision appeal-info) decision-pending) err-already-decided)
    
    ;; Validate decision
    (asserts! 
      (or 
        (is-eq decision decision-upheld)
        (or (is-eq decision decision-overturned) (is-eq decision decision-modified))
      )
      err-invalid-decision
    )
    
    ;; Update appeal
    (map-set appeals
      { appeal-id: appeal-id }
      (merge appeal-info {
        decision: decision,
        decision-reason: decision-reason,
        status: status-decided,
        decided-block: stacks-block-height
      })
    )
    
    ;; Update reviewer stats
    (let
      (
        (reviewer-info (unwrap-panic (map-get? reviewers { reviewer: tx-sender })))
      )
      (map-set reviewers
        { reviewer: tx-sender }
        (merge reviewer-info {
          active-appeals: (- (get active-appeals reviewer-info) u1),
          total-reviews: (+ (get total-reviews reviewer-info) u1)
        })
      )
    )
    
    ;; Update decision statistics
    (if (is-eq decision decision-upheld)
      (var-set total-upheld (+ (var-get total-upheld) u1))
      (if (is-eq decision decision-overturned)
        (var-set total-overturned (+ (var-get total-overturned) u1))
        true
      )
    )
    
    ;; Log activity
    (unwrap-panic (log-activity appeal-id "Appeal decided"))
    
    (ok true)
  )
)

(define-public (close-appeal (appeal-id uint))
  (let
    (
      (appeal-info (unwrap! (map-get? appeals { appeal-id: appeal-id }) err-appeal-not-found))
    )
    ;; Only contract owner or appellant can close
    (asserts! 
      (or 
        (is-eq tx-sender contract-owner)
        (is-eq tx-sender (get appellant appeal-info))
      )
      err-not-authorized
    )
    
    ;; Update status
    (map-set appeals
      { appeal-id: appeal-id }
      (merge appeal-info { status: status-closed })
    )
    
    ;; Log activity
    (unwrap-panic (log-activity appeal-id "Appeal closed"))
    
    (ok true)
  )
)

;; Public helper functions

(define-public (log-activity (appeal-id uint) (action (string-ascii 100)))
  (begin
    ;; Add log entry
    (let
      (
        (log-count (get count (get-activity-log-count appeal-id)))
      )
      (map-set appeal-activity-log
        { appeal-id: appeal-id, log-index: log-count }
        {
          actor: tx-sender,
          action: action,
          timestamp: stacks-block-height
        }
      )
      
      ;; Update log count
      (map-set appeal-log-count
        { appeal-id: appeal-id }
        { count: (+ log-count u1) }
      )
    )
    
    (ok true)
  )
)

