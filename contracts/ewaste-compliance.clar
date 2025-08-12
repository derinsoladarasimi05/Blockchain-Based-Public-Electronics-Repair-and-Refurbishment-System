;; E-Waste Disposal Compliance Contract
;; Manages electronic waste disposal tracking and compliance

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-ALREADY-EXISTS (err u201))
(define-constant ERR-NOT-FOUND (err u202))
(define-constant ERR-INVALID-INPUT (err u203))
(define-constant ERR-FACILITY-NOT-APPROVED (err u204))
(define-constant ERR-DISPOSAL-LIMIT-EXCEEDED (err u205))

;; Data Variables
(define-data-var next-disposal-id uint u1)
(define-data-var next-facility-id uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var monthly-disposal-limit uint u10000) ;; kg

;; Data Maps
(define-map disposal-facilities
  { facility-id: uint }
  {
    name: (string-ascii 100),
    address: (string-ascii 150),
    license-number: (string-ascii 50),
    certification-level: uint,
    approved: bool,
    capacity-kg: uint,
    specializations: (string-ascii 200)
  }
)

(define-map disposal-records
  { disposal-id: uint }
  {
    business-license: uint,
    facility-id: uint,
    waste-type: (string-ascii 100),
    quantity-kg: uint,
    disposal-date: uint,
    certificate-hash: (string-ascii 64),
    verified: bool,
    environmental-impact-score: uint
  }
)

(define-map business-disposal-totals
  { business-license: uint, month: uint, year: uint }
  { total-kg: uint }
)

(define-map facility-performance
  { facility-id: uint, month: uint, year: uint }
  {
    total-processed-kg: uint,
    compliance-score: uint,
    violations: uint
  }
)

(define-map waste-type-registry
  { waste-type: (string-ascii 100) }
  {
    hazard-level: uint,
    disposal-requirements: (string-ascii 300),
    environmental-impact: uint,
    approved: bool
  }
)

;; Private Functions
(define-private (is-admin (caller principal))
  (is-eq caller (var-get contract-admin))
)

(define-private (is-facility-approved (facility-id uint))
  (match (map-get? disposal-facilities { facility-id: facility-id })
    facility-data (get approved facility-data)
    false
  )
)

(define-private (get-current-month)
  (/ block-height u4380) ;; Approximate blocks per month
)

(define-private (get-current-year)
  (/ block-height u52560) ;; Approximate blocks per year
)

;; Public Functions

;; Register disposal facility
(define-public (register-facility (name (string-ascii 100))
                                 (address (string-ascii 150))
                                 (license-number (string-ascii 50))
                                 (capacity-kg uint)
                                 (specializations (string-ascii 200)))
  (let ((facility-id (var-get next-facility-id)))

    ;; Check admin authorization
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)

    ;; Validate inputs
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len license-number) u0) ERR-INVALID-INPUT)
    (asserts! (> capacity-kg u0) ERR-INVALID-INPUT)

    ;; Create facility record
    (map-set disposal-facilities
      { facility-id: facility-id }
      {
        name: name,
        address: address,
        license-number: license-number,
        certification-level: u1,
        approved: true,
        capacity-kg: capacity-kg,
        specializations: specializations
      }
    )

    ;; Increment facility counter
    (var-set next-facility-id (+ facility-id u1))

    (ok facility-id)
  )
)

;; Record waste disposal
(define-public (record-disposal (business-license uint)
                               (facility-id uint)
                               (waste-type (string-ascii 100))
                               (quantity-kg uint)
                               (certificate-hash (string-ascii 64)))
  (let ((disposal-id (var-get next-disposal-id))
        (current-month (get-current-month))
        (current-year (get-current-year))
        (waste-data (unwrap! (map-get? waste-type-registry { waste-type: waste-type }) ERR-NOT-FOUND)))

    ;; Validate facility is approved
    (asserts! (is-facility-approved facility-id) ERR-FACILITY-NOT-APPROVED)

    ;; Validate inputs
    (asserts! (> quantity-kg u0) ERR-INVALID-INPUT)
    (asserts! (> (len certificate-hash) u0) ERR-INVALID-INPUT)
    (asserts! (get approved waste-data) ERR-INVALID-INPUT)

    ;; Check monthly disposal limit
    (let ((current-total (default-to u0
                           (get total-kg
                             (map-get? business-disposal-totals
                               { business-license: business-license, month: current-month, year: current-year })))))
      (asserts! (<= (+ current-total quantity-kg) (var-get monthly-disposal-limit)) ERR-DISPOSAL-LIMIT-EXCEEDED)
    )

    ;; Create disposal record
    (map-set disposal-records
      { disposal-id: disposal-id }
      {
        business-license: business-license,
        facility-id: facility-id,
        waste-type: waste-type,
        quantity-kg: quantity-kg,
        disposal-date: block-height,
        certificate-hash: certificate-hash,
        verified: false,
        environmental-impact-score: (get environmental-impact waste-data)
      }
    )

    ;; Update business disposal totals
    (let ((current-total (default-to u0
                           (get total-kg
                             (map-get? business-disposal-totals
                               { business-license: business-license, month: current-month, year: current-year })))))
      (map-set business-disposal-totals
        { business-license: business-license, month: current-month, year: current-year }
        { total-kg: (+ current-total quantity-kg) }
      )
    )

    ;; Update facility performance
    (let ((facility-total (default-to u0
                            (get total-processed-kg
                              (map-get? facility-performance
                                { facility-id: facility-id, month: current-month, year: current-year })))))
      (map-set facility-performance
        { facility-id: facility-id, month: current-month, year: current-year }
        {
          total-processed-kg: (+ facility-total quantity-kg),
          compliance-score: u100,
          violations: u0
        }
      )
    )

    ;; Increment disposal counter
    (var-set next-disposal-id (+ disposal-id u1))

    (ok disposal-id)
  )
)

;; Verify disposal certificate
(define-public (verify-disposal (disposal-id uint))
  (let ((disposal-data (unwrap! (map-get? disposal-records { disposal-id: disposal-id }) ERR-NOT-FOUND)))

    ;; Check admin authorization
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)

    ;; Update verification status
    (map-set disposal-records
      { disposal-id: disposal-id }
      (merge disposal-data { verified: true })
    )

    (ok true)
  )
)

;; Register waste type
(define-public (register-waste-type (waste-type (string-ascii 100))
                                   (hazard-level uint)
                                   (disposal-requirements (string-ascii 300))
                                   (environmental-impact uint))
  (begin
    ;; Check admin authorization
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)

    ;; Validate inputs
    (asserts! (> (len waste-type) u0) ERR-INVALID-INPUT)
    (asserts! (<= hazard-level u5) ERR-INVALID-INPUT)
    (asserts! (<= environmental-impact u100) ERR-INVALID-INPUT)

    ;; Register waste type
    (map-set waste-type-registry
      { waste-type: waste-type }
      {
        hazard-level: hazard-level,
        disposal-requirements: disposal-requirements,
        environmental-impact: environmental-impact,
        approved: true
      }
    )

    (ok true)
  )
)

;; Update facility compliance score
(define-public (update-facility-compliance (facility-id uint)
                                          (month uint)
                                          (year uint)
                                          (compliance-score uint)
                                          (violations uint))
  (let ((performance-data (default-to
                            { total-processed-kg: u0, compliance-score: u100, violations: u0 }
                            (map-get? facility-performance { facility-id: facility-id, month: month, year: year }))))

    ;; Check admin authorization
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)

    ;; Validate score
    (asserts! (<= compliance-score u100) ERR-INVALID-INPUT)

    ;; Update performance record
    (map-set facility-performance
      { facility-id: facility-id, month: month, year: year }
      (merge performance-data {
        compliance-score: compliance-score,
        violations: violations
      })
    )

    ;; Suspend facility if compliance too low
    (if (< compliance-score u60)
      (let ((facility-data (unwrap! (map-get? disposal-facilities { facility-id: facility-id }) ERR-NOT-FOUND)))
        (map-set disposal-facilities
          { facility-id: facility-id }
          (merge facility-data { approved: false })
        )
      )
      true
    )

    (ok true)
  )
)

;; Set monthly disposal limit
(define-public (set-disposal-limit (new-limit uint))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (var-set monthly-disposal-limit new-limit)
    (ok true)
  )
)

;; Read-only Functions

;; Get disposal facility details
(define-read-only (get-facility (facility-id uint))
  (map-get? disposal-facilities { facility-id: facility-id })
)

;; Get disposal record
(define-read-only (get-disposal-record (disposal-id uint))
  (map-get? disposal-records { disposal-id: disposal-id })
)

;; Get business disposal totals
(define-read-only (get-business-disposal-total (business-license uint) (month uint) (year uint))
  (map-get? business-disposal-totals { business-license: business-license, month: month, year: year })
)

;; Get facility performance
(define-read-only (get-facility-performance (facility-id uint) (month uint) (year uint))
  (map-get? facility-performance { facility-id: facility-id, month: month, year: year })
)

;; Get waste type info
(define-read-only (get-waste-type (waste-type (string-ascii 100)))
  (map-get? waste-type-registry { waste-type: waste-type })
)

;; Get monthly disposal limit
(define-read-only (get-disposal-limit)
  (var-get monthly-disposal-limit)
)

;; Get next disposal ID
(define-read-only (get-next-disposal-id)
  (var-get next-disposal-id)
)

;; Get next facility ID
(define-read-only (get-next-facility-id)
  (var-get next-facility-id)
)
