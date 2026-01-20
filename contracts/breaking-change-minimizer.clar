;; title: breaking-change-minimizer
;; version: 1.0.0
;; summary: Treats all errors as 'probably fine' until prod explodes
;; description: Manages breaking change detection and error suppression strategies

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-severity (err u202))
(define-constant err-invalid-status (err u203))
(define-constant err-already-suppressed (err u204))

;; Error severity levels
(define-constant severity-info u1)
(define-constant severity-warning u2)
(define-constant severity-error u3)
(define-constant severity-critical u4)

;; Deployment status
(define-constant status-pending u1)
(define-constant status-deployed u2)
(define-constant status-failed u3)
(define-constant status-rolled-back u4)

;; Data Variables
(define-data-var total-errors uint u0)
(define-data-var total-deployments uint u0)
(define-data-var suppression-enabled bool true)
(define-data-var max-severity-threshold uint severity-error)

;; Data Maps
(define-map error-logs
  { error-id: uint }
  {
    error-type: (string-ascii 64),
    message: (string-ascii 256),
    severity: uint,
    timestamp: uint,
    suppressed: bool,
    deployment-id: uint,
    resolved: bool
  }
)

(define-map deployment-tracking
  { deployment-id: uint }
  {
    version: (string-ascii 32),
    timestamp: uint,
    status: uint,
    error-count: uint,
    critical-errors: uint,
    stable: bool
  }
)

(define-map error-suppression-rules
  { rule-id: uint }
  {
    error-pattern: (string-ascii 128),
    max-severity: uint,
    active: bool,
    created-at: uint
  }
)

(define-map production-metrics
  { deployment-id: uint, metric-type: (string-ascii 32) }
  {
    value: uint,
    timestamp: uint,
    status: (string-ascii 32)
  }
)

(define-map stability-scores
  { deployment-id: uint }
  {
    score: uint,
    sample-size: uint,
    last-updated: uint
  }
)

;; Public Functions

;; Log an error
(define-public (log-error (error-type (string-ascii 64)) (message (string-ascii 256)) (severity uint) (deployment-id uint))
  (let
    (
      (error-id (+ (var-get total-errors) u1))
    )
    (asserts! (and (>= severity severity-info) (<= severity severity-critical)) err-invalid-severity)
    
    (map-set error-logs
      { error-id: error-id }
      {
        error-type: error-type,
        message: message,
        severity: severity,
        timestamp: stacks-block-height,
        suppressed: false,
        deployment-id: deployment-id,
        resolved: false
      }
    )
    
    ;; Update deployment error count
    (match (map-get? deployment-tracking { deployment-id: deployment-id })
      deployment
      (map-set deployment-tracking
        { deployment-id: deployment-id }
        (merge deployment {
          error-count: (+ (get error-count deployment) u1),
          critical-errors: (if (is-eq severity severity-critical)
                              (+ (get critical-errors deployment) u1)
                              (get critical-errors deployment))
        })
      )
      true
    )
    
    (var-set total-errors error-id)
    (ok error-id)
  )
)

;; Create deployment record
(define-public (create-deployment (version (string-ascii 32)))
  (let
    (
      (deployment-id (+ (var-get total-deployments) u1))
    )
    (map-set deployment-tracking
      { deployment-id: deployment-id }
      {
        version: version,
        timestamp: stacks-block-height,
        status: status-pending,
        error-count: u0,
        critical-errors: u0,
        stable: false
      }
    )
    
    (var-set total-deployments deployment-id)
    (ok deployment-id)
  )
)

;; Update deployment status
(define-public (update-deployment-status (deployment-id uint) (new-status uint))
  (let
    (
      (deployment (unwrap! (map-get? deployment-tracking { deployment-id: deployment-id }) err-not-found))
    )
    (asserts! (and (>= new-status status-pending) (<= new-status status-rolled-back)) err-invalid-status)
    
    (map-set deployment-tracking
      { deployment-id: deployment-id }
      (merge deployment { status: new-status })
    )
    (ok true)
  )
)

;; Suppress an error
(define-public (suppress-error (error-id uint))
  (let
    (
      (error-log (unwrap! (map-get? error-logs { error-id: error-id }) err-not-found))
    )
    (asserts! (var-get suppression-enabled) err-owner-only)
    (asserts! (not (get suppressed error-log)) err-already-suppressed)
    
    (map-set error-logs
      { error-id: error-id }
      (merge error-log { suppressed: true })
    )
    (ok true)
  )
)

;; Mark error as resolved
(define-public (resolve-error (error-id uint))
  (let
    (
      (error-log (unwrap! (map-get? error-logs { error-id: error-id }) err-not-found))
    )
    (map-set error-logs
      { error-id: error-id }
      (merge error-log { resolved: true })
    )
    (ok true)
  )
)

;; Add error suppression rule
(define-public (add-suppression-rule (rule-id uint) (error-pattern (string-ascii 128)) (max-severity uint))
  (begin
    (asserts! (and (>= max-severity severity-info) (<= max-severity severity-critical)) err-invalid-severity)
    
    (map-set error-suppression-rules
      { rule-id: rule-id }
      {
        error-pattern: error-pattern,
        max-severity: max-severity,
        active: true,
        created-at: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Toggle suppression rule
(define-public (toggle-suppression-rule (rule-id uint) (active bool))
  (let
    (
      (rule (unwrap! (map-get? error-suppression-rules { rule-id: rule-id }) err-not-found))
    )
    (map-set error-suppression-rules
      { rule-id: rule-id }
      (merge rule { active: active })
    )
    (ok true)
  )
)

;; Record production metric
(define-public (record-metric (deployment-id uint) (metric-type (string-ascii 32)) (value uint) (metric-status (string-ascii 32)))
  (begin
    (map-set production-metrics
      { deployment-id: deployment-id, metric-type: metric-type }
      {
        value: value,
        timestamp: stacks-block-height,
        status: metric-status
      }
    )
    (ok true)
  )
)

;; Update stability score
(define-public (update-stability-score (deployment-id uint) (score uint) (sample-size uint))
  (begin
    (asserts! (<= score u100) err-invalid-severity)
    
    (map-set stability-scores
      { deployment-id: deployment-id }
      {
        score: score,
        sample-size: sample-size,
        last-updated: stacks-block-height
      }
    )
    
    ;; Update deployment stability flag if score is high
    (match (map-get? deployment-tracking { deployment-id: deployment-id })
      deployment
      (map-set deployment-tracking
        { deployment-id: deployment-id }
        (merge deployment { stable: (>= score u80) })
      )
      true
    )
    (ok true)
  )
)

;; Admin: Toggle suppression system
(define-public (toggle-suppression (enabled bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set suppression-enabled enabled)
    (ok true)
  )
)

;; Admin: Set severity threshold
(define-public (set-severity-threshold (threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= threshold severity-info) (<= threshold severity-critical)) err-invalid-severity)
    (var-set max-severity-threshold threshold)
    (ok true)
  )
)

;; Read-Only Functions

;; Get error log
(define-read-only (get-error (error-id uint))
  (map-get? error-logs { error-id: error-id })
)

;; Get deployment
(define-read-only (get-deployment (deployment-id uint))
  (map-get? deployment-tracking { deployment-id: deployment-id })
)

;; Get suppression rule
(define-read-only (get-suppression-rule (rule-id uint))
  (map-get? error-suppression-rules { rule-id: rule-id })
)

;; Get production metric
(define-read-only (get-metric (deployment-id uint) (metric-type (string-ascii 32)))
  (map-get? production-metrics { deployment-id: deployment-id, metric-type: metric-type })
)

;; Get stability score
(define-read-only (get-stability-score (deployment-id uint))
  (map-get? stability-scores { deployment-id: deployment-id })
)

;; Get total errors
(define-read-only (get-total-errors)
  (ok (var-get total-errors))
)

;; Get total deployments
(define-read-only (get-total-deployments)
  (ok (var-get total-deployments))
)

;; Check if suppression is enabled
(define-read-only (is-suppression-enabled)
  (ok (var-get suppression-enabled))
)

;; Get severity threshold
(define-read-only (get-severity-threshold)
  (ok (var-get max-severity-threshold))
)

;; Check if deployment is stable
(define-read-only (is-deployment-stable (deployment-id uint))
  (match (map-get? deployment-tracking { deployment-id: deployment-id })
    deployment (ok (get stable deployment))
    err-not-found
  )
)

