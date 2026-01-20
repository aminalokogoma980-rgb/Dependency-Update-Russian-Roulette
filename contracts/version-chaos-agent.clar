;; title: version-chaos-agent
;; version: 1.0.0
;; summary: Selects 'latest' with reckless confidence
;; description: Manages dependency version selection with automated update strategies

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-version (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-confidence (err u104))

;; Strategy constants
(define-constant strategy-latest u1)
(define-constant strategy-stable u2)
(define-constant strategy-conservative u3)

;; Data Variables
(define-data-var total-dependencies uint u0)
(define-data-var total-updates uint u0)
(define-data-var default-strategy uint strategy-latest)
(define-data-var auto-update-enabled bool true)

;; Data Maps
(define-map dependencies
  { dependency-id: uint }
  {
    name: (string-ascii 64),
    current-version: (string-ascii 32),
    latest-version: (string-ascii 32),
    last-updated: uint,
    confidence-score: uint,
    update-count: uint,
    strategy: uint
  }
)

(define-map dependency-name-to-id
  { name: (string-ascii 64) }
  { dependency-id: uint }
)

(define-map update-history
  { dependency-id: uint, update-index: uint }
  {
    from-version: (string-ascii 32),
    to-version: (string-ascii 32),
    timestamp: uint,
    success: bool,
    confidence: uint
  }
)

(define-map version-snapshots
  { dependency-id: uint, snapshot-id: uint }
  {
    version: (string-ascii 32),
    timestamp: uint,
    stable: bool
  }
)

;; Public Functions

;; Register a new dependency
(define-public (register-dependency (name (string-ascii 64)) (initial-version (string-ascii 32)))
  (let
    (
      (new-id (+ (var-get total-dependencies) u1))
    )
    (asserts! (is-none (map-get? dependency-name-to-id { name: name })) err-already-exists)
    (asserts! (> (len initial-version) u0) err-invalid-version)
    
    (map-set dependencies
      { dependency-id: new-id }
      {
        name: name,
        current-version: initial-version,
        latest-version: initial-version,
        last-updated: stacks-block-height,
        confidence-score: u100,
        update-count: u0,
        strategy: (var-get default-strategy)
      }
    )
    
    (map-set dependency-name-to-id
      { name: name }
      { dependency-id: new-id }
    )
    
    (var-set total-dependencies new-id)
    (ok new-id)
  )
)

;; Update dependency to latest version
(define-public (update-to-latest (dependency-id uint) (new-version (string-ascii 32)))
  (let
    (
      (dependency (unwrap! (map-get? dependencies { dependency-id: dependency-id }) err-not-found))
      (current-version (get current-version dependency))
      (update-count (get update-count dependency))
    )
    (asserts! (> (len new-version) u0) err-invalid-version)
    
    ;; Record update history
    (map-set update-history
      { dependency-id: dependency-id, update-index: update-count }
      {
        from-version: current-version,
        to-version: new-version,
        timestamp: stacks-block-height,
        success: true,
        confidence: u100
      }
    )
    
    ;; Update dependency
    (map-set dependencies
      { dependency-id: dependency-id }
      (merge dependency {
        current-version: new-version,
        latest-version: new-version,
        last-updated: stacks-block-height,
        update-count: (+ update-count u1)
      })
    )
    
    (var-set total-updates (+ (var-get total-updates) u1))
    (ok true)
  )
)

;; Set confidence score for a dependency
(define-public (set-confidence-score (dependency-id uint) (score uint))
  (let
    (
      (dependency (unwrap! (map-get? dependencies { dependency-id: dependency-id }) err-not-found))
    )
    (asserts! (<= score u100) err-invalid-confidence)
    
    (map-set dependencies
      { dependency-id: dependency-id }
      (merge dependency { confidence-score: score })
    )
    (ok true)
  )
)

;; Create version snapshot for rollback
(define-public (create-snapshot (dependency-id uint) (snapshot-id uint))
  (let
    (
      (dependency (unwrap! (map-get? dependencies { dependency-id: dependency-id }) err-not-found))
      (current-version (get current-version dependency))
    )
    (map-set version-snapshots
      { dependency-id: dependency-id, snapshot-id: snapshot-id }
      {
        version: current-version,
        timestamp: stacks-block-height,
        stable: true
      }
    )
    (ok true)
  )
)

;; Rollback to snapshot version
(define-public (rollback-to-snapshot (dependency-id uint) (snapshot-id uint))
  (let
    (
      (dependency (unwrap! (map-get? dependencies { dependency-id: dependency-id }) err-not-found))
      (snapshot (unwrap! (map-get? version-snapshots { dependency-id: dependency-id, snapshot-id: snapshot-id }) err-not-found))
      (rollback-version (get version snapshot))
    )
    (map-set dependencies
      { dependency-id: dependency-id }
      (merge dependency {
        current-version: rollback-version,
        last-updated: stacks-block-height
      })
    )
    (ok rollback-version)
  )
)

;; Set update strategy for dependency
(define-public (set-update-strategy (dependency-id uint) (strategy uint))
  (let
    (
      (dependency (unwrap! (map-get? dependencies { dependency-id: dependency-id }) err-not-found))
    )
    (asserts! (or (is-eq strategy strategy-latest) 
                  (or (is-eq strategy strategy-stable) 
                      (is-eq strategy strategy-conservative))) 
              err-invalid-version)
    
    (map-set dependencies
      { dependency-id: dependency-id }
      (merge dependency { strategy: strategy })
    )
    (ok true)
  )
)

;; Admin: Set default strategy
(define-public (set-default-strategy (strategy uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set default-strategy strategy)
    (ok true)
  )
)

;; Admin: Toggle auto-update
(define-public (toggle-auto-update (enabled bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set auto-update-enabled enabled)
    (ok true)
  )
)

;; Read-Only Functions

;; Get dependency by ID
(define-read-only (get-dependency (dependency-id uint))
  (map-get? dependencies { dependency-id: dependency-id })
)

;; Get dependency ID by name
(define-read-only (get-dependency-id (name (string-ascii 64)))
  (map-get? dependency-name-to-id { name: name })
)

;; Get update history
(define-read-only (get-update-history (dependency-id uint) (update-index uint))
  (map-get? update-history { dependency-id: dependency-id, update-index: update-index })
)

;; Get version snapshot
(define-read-only (get-snapshot (dependency-id uint) (snapshot-id uint))
  (map-get? version-snapshots { dependency-id: dependency-id, snapshot-id: snapshot-id })
)

;; Get total dependencies
(define-read-only (get-total-dependencies)
  (ok (var-get total-dependencies))
)

;; Get total updates
(define-read-only (get-total-updates)
  (ok (var-get total-updates))
)

;; Check if auto-update is enabled
(define-read-only (is-auto-update-enabled)
  (ok (var-get auto-update-enabled))
)

;; Get default strategy
(define-read-only (get-default-strategy)
  (ok (var-get default-strategy))
)

;; Check if dependency needs update
(define-read-only (needs-update (dependency-id uint))
  (match (map-get? dependencies { dependency-id: dependency-id })
    dependency (ok (not (is-eq (get current-version dependency) (get latest-version dependency))))
    err-not-found
  )
)

