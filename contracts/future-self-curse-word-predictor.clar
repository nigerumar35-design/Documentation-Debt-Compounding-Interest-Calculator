;; future-self-curse-word-predictor
;; Estimates profanity volume when revisiting undocumented code

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))

;; Profanity level constants
(define-constant profanity-mild u1)
(define-constant profanity-moderate u2)
(define-constant profanity-severe u3)
(define-constant profanity-extreme u4)

;; Time decay multipliers (measured in blocks)
(define-constant blocks-per-day u144)
(define-constant blocks-per-week u1008)
(define-constant blocks-per-month u4320)

;; Data Variables
(define-data-var next-code-id uint u0)
(define-data-var total-tracked-segments uint u0)
(define-data-var global-frustration-index uint u0)

;; Data Maps
(define-map code-segments
  { segment-id: uint }
  {
    owner: principal,
    complexity-score: uint,
    lines-of-code: uint,
    created-at-block: uint,
    last-visited-block: uint,
    has-comments: bool,
    team-turnover-count: uint,
    predicted-profanity-level: uint,
    actual-profanity-reported: (optional uint)
  }
)

(define-map developer-frustration
  { developer: principal }
  {
    total-segments-visited: uint,
    total-curses-predicted: uint,
    total-curses-actual: uint,
    accuracy-score: uint
  }
)

(define-map segment-access-log
  { segment-id: uint, accessor: principal }
  {
    access-count: uint,
    last-access-block: uint,
    frustration-reported: bool
  }
)

;; Private Functions

;; Calculate complexity multiplier based on lines of code
(define-private (calculate-complexity-multiplier (lines uint))
  (if (< lines u50)
    u1
    (if (< lines u200)
      u2
      (if (< lines u500)
        u3
        u4
      )
    )
  )
)

;; Calculate time decay factor
(define-private (calculate-time-decay (created-block uint) (current-block uint))
  (let
    (
      (blocks-elapsed (- current-block created-block))
    )
    (if (< blocks-elapsed blocks-per-week)
      u1
      (if (< blocks-elapsed blocks-per-month)
        u2
        (if (< blocks-elapsed (* blocks-per-month u3))
          u3
          u4
        )
      )
    )
  )
)

;; Calculate team turnover multiplier
(define-private (calculate-turnover-multiplier (turnover-count uint))
  (if (is-eq turnover-count u0)
    u1
    (if (is-eq turnover-count u1)
      u2
      (if (is-eq turnover-count u2)
        u3
        u4
      )
    )
  )
)

;; Calculate predicted profanity level
(define-private (predict-profanity-level
  (complexity uint)
  (has-comments bool)
  (time-decay uint)
  (turnover uint))
  (let
    (
      (base-score (* complexity time-decay))
      (turnover-adjusted (* base-score turnover))
      (comment-penalty (if has-comments u0 u2))
      (final-score (+ turnover-adjusted comment-penalty))
    )
    (if (< final-score u5)
      profanity-mild
      (if (< final-score u10)
        profanity-moderate
        (if (< final-score u20)
          profanity-severe
          profanity-extreme
        )
      )
    )
  )
)

;; Public Functions

;; Register a new undocumented code segment
(define-public (register-code-segment
  (complexity-score uint)
  (lines-of-code uint)
  (has-comments bool))
  (let
    (
      (segment-id (var-get next-code-id))
      (current-block stacks-block-height)
      (complexity-mult (calculate-complexity-multiplier lines-of-code))
      (predicted-level (predict-profanity-level 
        complexity-mult 
        has-comments 
        u1 
        u0))
    )
    (asserts! (> complexity-score u0) err-invalid-input)
    (asserts! (> lines-of-code u0) err-invalid-input)
    
    (map-set code-segments
      { segment-id: segment-id }
      {
        owner: tx-sender,
        complexity-score: complexity-score,
        lines-of-code: lines-of-code,
        created-at-block: current-block,
        last-visited-block: current-block,
        has-comments: has-comments,
        team-turnover-count: u0,
        predicted-profanity-level: predicted-level,
        actual-profanity-reported: none
      }
    )
    
    (var-set next-code-id (+ segment-id u1))
    (var-set total-tracked-segments (+ (var-get total-tracked-segments) u1))
    
    (ok segment-id)
  )
)

;; Visit a code segment and update prediction
(define-public (visit-code-segment (segment-id uint))
  (let
    (
      (segment-data (unwrap! (map-get? code-segments { segment-id: segment-id }) err-not-found))
      (current-block stacks-block-height)
      (time-decay (calculate-time-decay (get created-at-block segment-data) current-block))
      (turnover-mult (calculate-turnover-multiplier (get team-turnover-count segment-data)))
      (complexity-mult (calculate-complexity-multiplier (get lines-of-code segment-data)))
      (new-prediction (predict-profanity-level 
        complexity-mult 
        (get has-comments segment-data) 
        time-decay 
        turnover-mult))
      (access-log (default-to 
        { access-count: u0, last-access-block: u0, frustration-reported: false }
        (map-get? segment-access-log { segment-id: segment-id, accessor: tx-sender })))
    )
    
    ;; Update segment data
    (map-set code-segments
      { segment-id: segment-id }
      (merge segment-data {
        last-visited-block: current-block,
        predicted-profanity-level: new-prediction
      })
    )
    
    ;; Update access log
    (map-set segment-access-log
      { segment-id: segment-id, accessor: tx-sender }
      {
        access-count: (+ (get access-count access-log) u1),
        last-access-block: current-block,
        frustration-reported: (get frustration-reported access-log)
      }
    )
    
    ;; Update developer frustration map
    (let
      (
        (dev-data (default-to
          { total-segments-visited: u0, total-curses-predicted: u0, total-curses-actual: u0, accuracy-score: u0 }
          (map-get? developer-frustration { developer: tx-sender })))
      )
      (map-set developer-frustration
        { developer: tx-sender }
        (merge dev-data {
          total-segments-visited: (+ (get total-segments-visited dev-data) u1),
          total-curses-predicted: (+ (get total-curses-predicted dev-data) new-prediction)
        })
      )
    )
    
    (ok new-prediction)
  )
)

;; Report actual profanity level experienced
(define-public (report-actual-profanity (segment-id uint) (actual-level uint))
  (let
    (
      (segment-data (unwrap! (map-get? code-segments { segment-id: segment-id }) err-not-found))
      (access-log (unwrap! 
        (map-get? segment-access-log { segment-id: segment-id, accessor: tx-sender })
        err-unauthorized))
    )
    (asserts! (<= actual-level profanity-extreme) err-invalid-input)
    (asserts! (> (get access-count access-log) u0) err-unauthorized)
    
    ;; Update segment with actual profanity
    (map-set code-segments
      { segment-id: segment-id }
      (merge segment-data {
        actual-profanity-reported: (some actual-level)
      })
    )
    
    ;; Update access log
    (map-set segment-access-log
      { segment-id: segment-id, accessor: tx-sender }
      (merge access-log { frustration-reported: true })
    )
    
    ;; Update global frustration index
    (var-set global-frustration-index (+ (var-get global-frustration-index) actual-level))
    
    ;; Update developer stats
    (let
      (
        (dev-data (unwrap! (map-get? developer-frustration { developer: tx-sender }) err-not-found))
      )
      (map-set developer-frustration
        { developer: tx-sender }
        (merge dev-data {
          total-curses-actual: (+ (get total-curses-actual dev-data) actual-level)
        })
      )
    )
    
    (ok true)
  )
)

;; Increment team turnover for a segment
(define-public (increment-team-turnover (segment-id uint))
  (let
    (
      (segment-data (unwrap! (map-get? code-segments { segment-id: segment-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner segment-data)) err-unauthorized)
    
    (map-set code-segments
      { segment-id: segment-id }
      (merge segment-data {
        team-turnover-count: (+ (get team-turnover-count segment-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-code-segment (segment-id uint))
  (map-get? code-segments { segment-id: segment-id })
)

(define-read-only (get-developer-stats (developer principal))
  (map-get? developer-frustration { developer: developer })
)

(define-read-only (get-segment-access (segment-id uint) (accessor principal))
  (map-get? segment-access-log { segment-id: segment-id, accessor: accessor })
)

(define-read-only (get-total-segments)
  (ok (var-get total-tracked-segments))
)

(define-read-only (get-global-frustration-index)
  (ok (var-get global-frustration-index))
)

(define-read-only (calculate-curse-prediction 
  (segment-id uint))
  (let
    (
      (segment-data (unwrap! (map-get? code-segments { segment-id: segment-id }) err-not-found))
      (current-block stacks-block-height)
      (time-decay (calculate-time-decay (get created-at-block segment-data) current-block))
      (turnover-mult (calculate-turnover-multiplier (get team-turnover-count segment-data)))
      (complexity-mult (calculate-complexity-multiplier (get lines-of-code segment-data)))
    )
    (ok (predict-profanity-level 
      complexity-mult 
      (get has-comments segment-data) 
      time-decay 
      turnover-mult))
  )
)

