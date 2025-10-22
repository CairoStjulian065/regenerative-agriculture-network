;; Farmer Support Contract
;; Provides financial and technical support for farmers transitioning to regenerative practices

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-amount (err u203))
(define-constant err-insufficient-funds (err u204))
(define-constant err-already-exists (err u205))
(define-constant err-invalid-status (err u206))
(define-constant err-loan-active (err u207))
(define-constant err-repayment-failed (err u208))
(define-constant err-not-approved (err u209))

;; Data Variables
(define-data-var next-farmer-id uint u0)
(define-data-var next-loan-id uint u0)
(define-data-var next-assistance-id uint u0)
(define-data-var total-loans-issued uint u0)
(define-data-var total-support-provided uint u0)
(define-data-var max-loan-amount uint u10000000000) ;; 10,000 STX in micro-STX
(define-data-var interest-rate uint u5) ;; 5% interest rate

;; Data Maps
(define-map farmers
  uint
  {
    wallet: principal,
    name: (string-ascii 100),
    location: (string-ascii 100),
    farm-size: uint,
    verified: bool,
    registered-at: uint,
    total-loans: uint,
    total-assistance: uint,
    reputation-score: uint
  }
)

(define-map farmer-wallets
  principal
  uint
)

(define-map loans
  uint
  {
    farmer-id: uint,
    amount: uint,
    interest-rate: uint,
    issued-at: uint,
    due-date: uint,
    amount-repaid: uint,
    status: (string-ascii 20),
    purpose: (string-ascii 200)
  }
)

(define-map assistance-requests
  uint
  {
    farmer-id: uint,
    request-type: (string-ascii 50),
    description: (string-ascii 300),
    status: (string-ascii 20),
    submitted-at: uint,
    resolved-at: uint,
    resolver: (optional principal)
  }
)

(define-map technical-advisors
  principal
  {
    name: (string-ascii 100),
    specialization: (string-ascii 100),
    active: bool,
    requests-handled: uint
  }
)

(define-map market-connections
  { farmer-id: uint, connection-index: uint }
  {
    buyer: principal,
    product-type: (string-ascii 100),
    established-at: uint,
    active: bool
  }
)

(define-map loan-approvers
  principal
  bool
)

;; Private Functions
(define-private (calculate-total-due (principal-amount uint) (interest uint))
  (+ principal-amount (/ (* principal-amount interest) u100))
)

(define-private (is-farmer-verified (farmer-id uint))
  (match (map-get? farmers farmer-id)
    farmer (get verified farmer)
    false
  )
)

;; Read-Only Functions
(define-read-only (get-farmer (farmer-id uint))
  (map-get? farmers farmer-id)
)

(define-read-only (get-farmer-by-wallet (wallet principal))
  (match (map-get? farmer-wallets wallet)
    farmer-id (map-get? farmers farmer-id)
    none
  )
)

(define-read-only (get-loan (loan-id uint))
  (map-get? loans loan-id)
)

(define-read-only (get-assistance-request (request-id uint))
  (map-get? assistance-requests request-id)
)

(define-read-only (get-technical-advisor (advisor principal))
  (map-get? technical-advisors advisor)
)

(define-read-only (is-loan-approver (account principal))
  (default-to false (map-get? loan-approvers account))
)

(define-read-only (get-total-loans-issued)
  (var-get total-loans-issued)
)

(define-read-only (get-total-support-provided)
  (var-get total-support-provided)
)

(define-read-only (get-max-loan-amount)
  (var-get max-loan-amount)
)

(define-read-only (get-interest-rate)
  (var-get interest-rate)
)

;; Public Functions
(define-public (register-farmer (name (string-ascii 100)) (location (string-ascii 100)) (farm-size uint))
  (let
    (
      (farmer-id (var-get next-farmer-id))
      (existing-farmer (map-get? farmer-wallets tx-sender))
    )
    (asserts! (is-none existing-farmer) err-already-exists)
    (asserts! (> farm-size u0) err-invalid-amount)
    (map-set farmers farmer-id
      {
        wallet: tx-sender,
        name: name,
        location: location,
        farm-size: farm-size,
        verified: false,
        registered-at: stacks-block-height,
        total-loans: u0,
        total-assistance: u0,
        reputation-score: u50
      }
    )
    (map-set farmer-wallets tx-sender farmer-id)
    (var-set next-farmer-id (+ farmer-id u1))
    (ok farmer-id)
  )
)

(define-public (apply-for-loan (amount uint) (duration-blocks uint) (purpose (string-ascii 200)))
  (let
    (
      (farmer-id (unwrap! (map-get? farmer-wallets tx-sender) err-not-found))
      (farmer (unwrap! (map-get? farmers farmer-id) err-not-found))
      (loan-id (var-get next-loan-id))
      (due-date (+ stacks-block-height duration-blocks))
      (rate (var-get interest-rate))
    )
    (asserts! (get verified farmer) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= amount (var-get max-loan-amount)) err-invalid-amount)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    (map-set loans loan-id
      {
        farmer-id: farmer-id,
        amount: amount,
        interest-rate: rate,
        issued-at: stacks-block-height,
        due-date: due-date,
        amount-repaid: u0,
        status: "pending",
        purpose: purpose
      }
    )
    (var-set next-loan-id (+ loan-id u1))
    (ok loan-id)
  )
)

(define-public (approve-loan (loan-id uint))
  (let
    (
      (loan (unwrap! (map-get? loans loan-id) err-not-found))
      (farmer (unwrap! (map-get? farmers (get farmer-id loan)) err-not-found))
      (farmer-wallet (get wallet farmer))
    )
    (asserts! (is-loan-approver tx-sender) err-unauthorized)
    (asserts! (is-eq (get status loan) "pending") err-invalid-status)
    (try! (as-contract (stx-transfer? (get amount loan) tx-sender farmer-wallet)))
    (map-set loans loan-id (merge loan { status: "active" }))
    (map-set farmers (get farmer-id loan)
      (merge farmer { total-loans: (+ (get total-loans farmer) u1) })
    )
    (var-set total-loans-issued (+ (var-get total-loans-issued) (get amount loan)))
    (ok true)
  )
)

(define-public (repay-loan (loan-id uint) (amount uint))
  (let
    (
      (loan (unwrap! (map-get? loans loan-id) err-not-found))
      (farmer-id (unwrap! (map-get? farmer-wallets tx-sender) err-not-found))
      (total-due (calculate-total-due (get amount loan) (get interest-rate loan)))
      (new-amount-repaid (+ (get amount-repaid loan) amount))
    )
    (asserts! (is-eq (get farmer-id loan) farmer-id) err-unauthorized)
    (asserts! (is-eq (get status loan) "active") err-invalid-status)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= new-amount-repaid total-due) err-invalid-amount)
    (try! (as-contract (stx-transfer? amount tx-sender (as-contract tx-sender))))
    (map-set loans loan-id
      (merge loan {
        amount-repaid: new-amount-repaid,
        status: (if (>= new-amount-repaid total-due) "completed" "active")
      })
    )
    (ok true)
  )
)

(define-public (request-assistance (request-type (string-ascii 50)) (description (string-ascii 300)))
  (let
    (
      (farmer-id (unwrap! (map-get? farmer-wallets tx-sender) err-not-found))
      (farmer (unwrap! (map-get? farmers farmer-id) err-not-found))
      (request-id (var-get next-assistance-id))
    )
    (asserts! (get verified farmer) err-unauthorized)
    (map-set assistance-requests request-id
      {
        farmer-id: farmer-id,
        request-type: request-type,
        description: description,
        status: "open",
        submitted-at: stacks-block-height,
        resolved-at: u0,
        resolver: none
      }
    )
    (var-set next-assistance-id (+ request-id u1))
    (ok request-id)
  )
)

(define-public (resolve-assistance (request-id uint))
  (let
    (
      (request (unwrap! (map-get? assistance-requests request-id) err-not-found))
      (advisor (unwrap! (map-get? technical-advisors tx-sender) err-unauthorized))
      (farmer (unwrap! (map-get? farmers (get farmer-id request)) err-not-found))
    )
    (asserts! (get active advisor) err-unauthorized)
    (asserts! (is-eq (get status request) "open") err-invalid-status)
    (map-set assistance-requests request-id
      (merge request {
        status: "resolved",
        resolved-at: stacks-block-height,
        resolver: (some tx-sender)
      })
    )
    (map-set technical-advisors tx-sender
      (merge advisor { requests-handled: (+ (get requests-handled advisor) u1) })
    )
    (map-set farmers (get farmer-id request)
      (merge farmer { total-assistance: (+ (get total-assistance farmer) u1) })
    )
    (var-set total-support-provided (+ (var-get total-support-provided) u1))
    (ok true)
  )
)

(define-public (establish-market-connection (farmer-id uint) (buyer principal) (product-type (string-ascii 100)))
  (let
    (
      (farmer (unwrap! (map-get? farmers farmer-id) err-not-found))
      (connection-index (get total-assistance farmer))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get verified farmer) err-unauthorized)
    (map-set market-connections { farmer-id: farmer-id, connection-index: connection-index }
      {
        buyer: buyer,
        product-type: product-type,
        established-at: stacks-block-height,
        active: true
      }
    )
    (ok true)
  )
)

;; Admin Functions
(define-public (verify-farmer (farmer-id uint))
  (let
    (
      (farmer (unwrap! (map-get? farmers farmer-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set farmers farmer-id (merge farmer { verified: true }))
    (ok true)
  )
)

(define-public (add-loan-approver (approver principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set loan-approvers approver true)
    (ok true)
  )
)

(define-public (remove-loan-approver (approver principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set loan-approvers approver false)
    (ok true)
  )
)

(define-public (register-technical-advisor (advisor principal) (name (string-ascii 100)) (specialization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set technical-advisors advisor
      {
        name: name,
        specialization: specialization,
        active: true,
        requests-handled: u0
      }
    )
    (ok true)
  )
)

(define-public (deactivate-advisor (advisor principal))
  (let
    (
      (advisor-info (unwrap! (map-get? technical-advisors advisor) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set technical-advisors advisor (merge advisor-info { active: false }))
    (ok true)
  )
)

(define-public (update-max-loan-amount (new-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-amount u0) err-invalid-amount)
    (var-set max-loan-amount new-amount)
    (ok true)
  )
)

(define-public (update-interest-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate u100) err-invalid-amount)
    (var-set interest-rate new-rate)
    (ok true)
  )
)

(define-public (update-farmer-reputation (farmer-id uint) (new-score uint))
  (let
    (
      (farmer (unwrap! (map-get? farmers farmer-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-score u100) err-invalid-amount)
    (map-set farmers farmer-id (merge farmer { reputation-score: new-score }))
    (ok true)
  )
)

(define-public (fund-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok true)
  )
)

;; title: farmer-support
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

