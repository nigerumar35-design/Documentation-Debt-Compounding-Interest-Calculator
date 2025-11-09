;; comment-to-confusion-amplifier
;; Measures how outdated comments increase debugging time

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-unauthorized (err u204))

;; Confusion level constants
(define-constant confusion-minimal u1)
(define-constant confusion-moderate u2)
(define-constant confusion-high u3)
(define-constant confusion-critical u4)

;; Staleness multipliers (in blocks)
(define-constant blocks-per-day u144)
(define-constant blocks-per-week u1008)
(define-constant blocks-per-month u4320)
(define-constant staleness-threshold-week u1008)
(define-constant staleness-threshold-month u4320)
(define-constant staleness-threshold-quarter u12960)

;; Data Variables
(define-data-var next-comment-id uint u0)
(define-data-var total-comments-tracked uint u0)
(define-data-var global-confusion-coefficient uint u100)
(define-data-var total-debugging-time-wasted uint u0)

;; Data Maps
(define-map comment-records
  { comment-id: uint }
  {
    owner: principal,
    code-reference: (string-ascii 256),
    comment-text-hash: (buff 32),
    created-at-block: uint,
    last-updated-block: uint,
    code-modified-count: uint,
    divergence-score: uint,
    confusion-level: uint,
    times-misled-developers: uint
  }
)

(define-map developer-confusion-stats
  { developer: principal }
  {
    total-comments-encountered: uint,
    total-time-wasted: uint,
    misleading-comments-found: uint,
    confusion-incidents: uint,
    average-confusion-level: uint
  }
)

(define-map comment-incident-log
  { comment-id: uint, developer: principal }
  {
    encounters: uint,
    time-spent-debugging: uint,
    reported-misleading: bool,
    confusion-rating: uint
  }
)

(define-map code-modification-history
  { comment-id: uint }
  {
    modification-count: uint,
    last-modification-block: uint,
    comment-updated: bool
  }
)

;; Private Functions

;; Calculate staleness multiplier based on time since last update
(define-private (calculate-staleness-multiplier (last-update-block uint) (current-block uint))
  (let
    (
      (blocks-since-update (- current-block last-update-block))
    )
    (if (< blocks-since-update staleness-threshold-week)
      u1
      (if (< blocks-since-update staleness-threshold-month)
        u2
        (if (< blocks-since-update staleness-threshold-quarter)
          u3
          u4
        )
      )
    )
  )
)

;; Calculate divergence score based on code modifications without comment updates
(define-private (calculate-divergence-score 
  (modification-count uint) 
  (comment-updated bool))
  (if comment-updated
    u0
    (if (< modification-count u3)
      u1
      (if (< modification-count u6)
        u2
        (if (< modification-count u10)
          u3
          u4
        )
      )
    )
  )
)

;; Calculate confusion level
(define-private (calculate-confusion-level
  (staleness uint)
  (divergence uint)
  (times-misled uint))
  (let
    (
      (base-confusion (* staleness divergence))
      (mislead-factor (if (> times-misled u0) (+ u1 times-misled) u1))
      (total-confusion (* base-confusion mislead-factor))
    )
    (if (< total-confusion u5)
      confusion-minimal
      (if (< total-confusion u15)
        confusion-moderate
        (if (< total-confusion u30)
          confusion-high
          confusion-critical
        )
      )
    )
  )
)

;; Calculate time multiplier based on confusion level
(define-private (calculate-time-multiplier (confusion-level uint))
  (if (is-eq confusion-level confusion-minimal)
    u2
    (if (is-eq confusion-level confusion-moderate)
      u5
      (if (is-eq confusion-level confusion-high)
        u10
        u20
      )
    )
  )
)

;; Public Functions

;; Register a new comment for tracking
(define-public (register-comment
  (code-reference (string-ascii 256))
  (comment-hash (buff 32)))
  (let
    (
      (comment-id (var-get next-comment-id))
      (current-block stacks-block-height)
    )
    (asserts! (> (len code-reference) u0) err-invalid-input)
    
    (map-set comment-records
      { comment-id: comment-id }
      {
        owner: tx-sender,
        code-reference: code-reference,
        comment-text-hash: comment-hash,
        created-at-block: current-block,
        last-updated-block: current-block,
        code-modified-count: u0,
        divergence-score: u0,
        confusion-level: confusion-minimal,
        times-misled-developers: u0
      }
    )
    
    (map-set code-modification-history
      { comment-id: comment-id }
      {
        modification-count: u0,
        last-modification-block: current-block,
        comment-updated: true
      }
    )
    
    (var-set next-comment-id (+ comment-id u1))
    (var-set total-comments-tracked (+ (var-get total-comments-tracked) u1))
    
    (ok comment-id)
  )
)

;; Record code modification without updating comment
(define-public (record-code-modification (comment-id uint))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
      (mod-history (unwrap! (map-get? code-modification-history { comment-id: comment-id }) err-not-found))
      (current-block stacks-block-height)
      (new-mod-count (+ (get modification-count mod-history) u1))
      (new-divergence (calculate-divergence-score new-mod-count false))
      (staleness (calculate-staleness-multiplier (get last-updated-block comment-data) current-block))
      (new-confusion (calculate-confusion-level staleness new-divergence (get times-misled-developers comment-data)))
    )
    
    (map-set comment-records
      { comment-id: comment-id }
      (merge comment-data {
        code-modified-count: new-mod-count,
        divergence-score: new-divergence,
        confusion-level: new-confusion
      })
    )
    
    (map-set code-modification-history
      { comment-id: comment-id }
      {
        modification-count: new-mod-count,
        last-modification-block: current-block,
        comment-updated: false
      }
    )
    
    (ok new-confusion)
  )
)

;; Update comment after code modification
(define-public (update-comment
  (comment-id uint)
  (new-comment-hash (buff 32)))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
      (mod-history (unwrap! (map-get? code-modification-history { comment-id: comment-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get owner comment-data)) err-unauthorized)
    
    (map-set comment-records
      { comment-id: comment-id }
      (merge comment-data {
        comment-text-hash: new-comment-hash,
        last-updated-block: current-block,
        divergence-score: u0,
        confusion-level: confusion-minimal
      })
    )
    
    (map-set code-modification-history
      { comment-id: comment-id }
      (merge mod-history {
        comment-updated: true,
        last-modification-block: current-block
      })
    )
    
    (ok true)
  )
)

;; Report confusion incident
(define-public (report-confusion-incident
  (comment-id uint)
  (time-wasted uint)
  (confusion-rating uint))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
      (incident-log (default-to
        { encounters: u0, time-spent-debugging: u0, reported-misleading: false, confusion-rating: u0 }
        (map-get? comment-incident-log { comment-id: comment-id, developer: tx-sender })))
      (dev-stats (default-to
        { total-comments-encountered: u0, total-time-wasted: u0, misleading-comments-found: u0, confusion-incidents: u0, average-confusion-level: u0 }
        (map-get? developer-confusion-stats { developer: tx-sender })))
    )
    (asserts! (<= confusion-rating confusion-critical) err-invalid-input)
    (asserts! (> time-wasted u0) err-invalid-input)
    
    ;; Update comment record
    (map-set comment-records
      { comment-id: comment-id }
      (merge comment-data {
        times-misled-developers: (+ (get times-misled-developers comment-data) u1)
      })
    )
    
    ;; Update incident log
    (map-set comment-incident-log
      { comment-id: comment-id, developer: tx-sender }
      {
        encounters: (+ (get encounters incident-log) u1),
        time-spent-debugging: (+ (get time-spent-debugging incident-log) time-wasted),
        reported-misleading: true,
        confusion-rating: confusion-rating
      }
    )
    
    ;; Update developer stats
    (map-set developer-confusion-stats
      { developer: tx-sender }
      {
        total-comments-encountered: (+ (get total-comments-encountered dev-stats) u1),
        total-time-wasted: (+ (get total-time-wasted dev-stats) time-wasted),
        misleading-comments-found: (+ (get misleading-comments-found dev-stats) u1),
        confusion-incidents: (+ (get confusion-incidents dev-stats) u1),
        average-confusion-level: confusion-rating
      }
    )
    
    ;; Update global stats
    (var-set total-debugging-time-wasted (+ (var-get total-debugging-time-wasted) time-wasted))
    (var-set global-confusion-coefficient (+ (var-get global-confusion-coefficient) confusion-rating))
    
    (ok true)
  )
)

;; Encounter a comment (track usage)
(define-public (encounter-comment (comment-id uint))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
      (incident-log (default-to
        { encounters: u0, time-spent-debugging: u0, reported-misleading: false, confusion-rating: u0 }
        (map-get? comment-incident-log { comment-id: comment-id, developer: tx-sender })))
      (dev-stats (default-to
        { total-comments-encountered: u0, total-time-wasted: u0, misleading-comments-found: u0, confusion-incidents: u0, average-confusion-level: u0 }
        (map-get? developer-confusion-stats { developer: tx-sender })))
    )
    
    (map-set comment-incident-log
      { comment-id: comment-id, developer: tx-sender }
      (merge incident-log {
        encounters: (+ (get encounters incident-log) u1)
      })
    )
    
    (map-set developer-confusion-stats
      { developer: tx-sender }
      (merge dev-stats {
        total-comments-encountered: (+ (get total-comments-encountered dev-stats) u1)
      })
    )
    
    (ok (get confusion-level comment-data))
  )
)

;; Read-only Functions

(define-read-only (get-comment-record (comment-id uint))
  (map-get? comment-records { comment-id: comment-id })
)

(define-read-only (get-developer-confusion-stats (developer principal))
  (map-get? developer-confusion-stats { developer: developer })
)

(define-read-only (get-comment-incident (comment-id uint) (developer principal))
  (map-get? comment-incident-log { comment-id: comment-id, developer: developer })
)

(define-read-only (get-modification-history (comment-id uint))
  (map-get? code-modification-history { comment-id: comment-id })
)

(define-read-only (get-total-tracked-comments)
  (ok (var-get total-comments-tracked))
)

(define-read-only (get-global-confusion-coefficient)
  (ok (var-get global-confusion-coefficient))
)

(define-read-only (get-total-time-wasted)
  (ok (var-get total-debugging-time-wasted))
)

(define-read-only (calculate-current-confusion
  (comment-id uint))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
      (current-block stacks-block-height)
      (staleness (calculate-staleness-multiplier (get last-updated-block comment-data) current-block))
      (divergence (get divergence-score comment-data))
      (times-misled (get times-misled-developers comment-data))
    )
    (ok (calculate-confusion-level staleness divergence times-misled))
  )
)

(define-read-only (estimate-debugging-time-multiplier
  (comment-id uint))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
      (confusion (get confusion-level comment-data))
    )
    (ok (calculate-time-multiplier confusion))
  )
)

