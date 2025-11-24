;; title: GlobalTrade
;; version: 1.0.0
;; summary: A robust escrow protocol for international tokenized trade
;; description: Secures large payments until successful delivery and inspection via multi-party confirmation

;; traits
;;

;; token definitions
;;

;; constants
;;

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-EXISTS (err u101))
(define-constant ERR-NOT-FOUND (err u102))
(define-constant ERR-INVALID-STATE (err u103))
(define-constant ERR-INSUFFICIENT-FUNDS (err u104))
(define-constant ERR-INVALID-AMOUNT (err u105))
(define-constant ERR-ALREADY-CONFIRMED (err u106))
(define-constant ERR-ALREADY-DISPUTED (err u107))
(define-constant ERR-TIMEOUT-NOT-REACHED (err u108))
(define-constant ERR-INVALID-INSPECTOR (err u109))

;; Trade states
(define-constant STATE-CREATED u0)
(define-constant STATE-FUNDED u1)
(define-constant STATE-SHIPPED u2)
(define-constant STATE-DELIVERED u3)
(define-constant STATE-INSPECTED u4)
(define-constant STATE-COMPLETED u5)
(define-constant STATE-DISPUTED u6)
(define-constant STATE-REFUNDED u7)
(define-constant STATE-CANCELLED u8)

;; Minimum escrow timeout (blocks)
(define-constant MIN-TIMEOUT u144) ;; ~24 hours

;; data vars
;;

;; Global trade counter
(define-data-var trade-nonce uint u0)

;; data maps
;;

;; Core trade data structure
(define-map trades
    uint
    {
        buyer: principal,
        seller: principal,
        inspector: (optional principal),
        amount: uint,
        state: uint,
        created-at: uint,
        timeout-block: uint,
        description: (string-ascii 256),
        buyer-confirmed: bool,
        seller-confirmed: bool,
        inspector-confirmed: bool,
        dispute-raised-by: (optional principal)
    }
)

;; Track trades by participant
(define-map user-trades
    { user: principal, trade-id: uint }
    bool
)

;; Dispute details
(define-map trade-disputes
    uint
    {
        raised-by: principal,
        raised-at: uint,
        reason: (string-ascii 512),
        resolved: bool,
        resolution: (optional (string-ascii 256))
    }
)

;; public functions
;;

;; Create a new trade escrow
;; @param seller: The seller's principal
;; @param amount: The escrow amount in microSTX
;; @param timeout-blocks: Number of blocks before timeout (minimum MIN-TIMEOUT)
;; @param description: Trade description
;; @param inspector: Optional third-party inspector
(define-public (create-trade
    (seller principal)
    (amount uint)
    (timeout-blocks uint)
    (description (string-ascii 256))
    (inspector (optional principal)))
    (let
        (
            (trade-id (+ (var-get trade-nonce) u1))
            (buyer tx-sender)
        )
        ;; Validations
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        (asserts! (>= timeout-blocks MIN-TIMEOUT) ERR-INVALID-STATE)
        (asserts! (not (is-eq buyer seller)) ERR-NOT-AUTHORIZED)

        ;; Store trade data
        (map-set trades trade-id {
            buyer: buyer,
            seller: seller,
            inspector: inspector,
            amount: amount,
            state: STATE-CREATED,
            created-at: stacks-block-height,
            timeout-block: (+ stacks-block-height timeout-blocks),
            description: description,
            buyer-confirmed: false,
            seller-confirmed: false,
            inspector-confirmed: false,
            dispute-raised-by: none
        })

        ;; Track participants
        (map-set user-trades { user: buyer, trade-id: trade-id } true)
        (map-set user-trades { user: seller, trade-id: trade-id } true)
        (match inspector
            inspector-principal (map-set user-trades { user: inspector-principal, trade-id: trade-id } true)
            true
        )

        ;; Increment nonce
        (var-set trade-nonce trade-id)

        (ok trade-id)
    )
)

;; Fund the escrow (buyer deposits funds)
;; @param trade-id: The trade identifier
(define-public (fund-trade (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (amount (get amount trade))
        )
        ;; Validations
        (asserts! (is-eq tx-sender (get buyer trade)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get state trade) STATE-CREATED) ERR-INVALID-STATE)

        ;; Transfer funds to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))

        ;; Update state
        (map-set trades trade-id (merge trade { state: STATE-FUNDED }))

        (ok true)
    )
)

;; Seller marks goods as shipped
;; @param trade-id: The trade identifier
(define-public (mark-shipped (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
        )
        ;; Validations
        (asserts! (is-eq tx-sender (get seller trade)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get state trade) STATE-FUNDED) ERR-INVALID-STATE)

        ;; Update state
        (map-set trades trade-id (merge trade { state: STATE-SHIPPED }))

        (ok true)
    )
)

;; Buyer marks goods as delivered
;; @param trade-id: The trade identifier
(define-public (mark-delivered (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
        )
        ;; Validations
        (asserts! (is-eq tx-sender (get buyer trade)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get state trade) STATE-SHIPPED) ERR-INVALID-STATE)

        ;; Update state
        (map-set trades trade-id (merge trade { state: STATE-DELIVERED }))

        (ok true)
    )
)

;; Inspector confirms inspection (if inspector exists)
;; @param trade-id: The trade identifier
(define-public (confirm-inspection (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (inspector-opt (get inspector trade))
        )
        ;; Validations
        (asserts! (is-some inspector-opt) ERR-INVALID-INSPECTOR)
        (asserts! (is-eq tx-sender (unwrap-panic inspector-opt)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get state trade) STATE-DELIVERED) ERR-INVALID-STATE)
        (asserts! (not (get inspector-confirmed trade)) ERR-ALREADY-CONFIRMED)

        ;; Update state
        (map-set trades trade-id (merge trade {
            state: STATE-INSPECTED,
            inspector-confirmed: true
        }))

        (ok true)
    )
)

;; Buyer confirms satisfaction and releases payment
;; @param trade-id: The trade identifier
(define-public (buyer-confirm (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (has-inspector (is-some (get inspector trade)))
            (required-state (if has-inspector STATE-INSPECTED STATE-DELIVERED))
        )
        ;; Validations
        (asserts! (is-eq tx-sender (get buyer trade)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get state trade) required-state) ERR-INVALID-STATE)
        (asserts! (not (get buyer-confirmed trade)) ERR-ALREADY-CONFIRMED)

        ;; Update confirmation
        (map-set trades trade-id (merge trade { buyer-confirmed: true }))

        ;; If seller also confirmed, complete the trade
        (if (get seller-confirmed trade)
            (complete-trade trade-id)
            (ok true)
        )
    )
)

;; Seller confirms receipt conditions met
;; @param trade-id: The trade identifier
(define-public (seller-confirm (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (has-inspector (is-some (get inspector trade)))
            (required-state (if has-inspector STATE-INSPECTED STATE-DELIVERED))
        )
        ;; Validations
        (asserts! (is-eq tx-sender (get seller trade)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get state trade) required-state) ERR-INVALID-STATE)
        (asserts! (not (get seller-confirmed trade)) ERR-ALREADY-CONFIRMED)

        ;; Update confirmation
        (map-set trades trade-id (merge trade { seller-confirmed: true }))

        ;; If buyer also confirmed, complete the trade
        (if (get buyer-confirmed trade)
            (complete-trade trade-id)
            (ok true)
        )
    )
)

;; Raise a dispute
;; @param trade-id: The trade identifier
;; @param reason: Dispute reason
(define-public (raise-dispute (trade-id uint) (reason (string-ascii 512)))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (state (get state trade))
        )
        ;; Validations
        (asserts! (or
            (is-eq tx-sender (get buyer trade))
            (is-eq tx-sender (get seller trade))
        ) ERR-NOT-AUTHORIZED)
        (asserts! (or
            (is-eq state STATE-FUNDED)
            (is-eq state STATE-SHIPPED)
            (is-eq state STATE-DELIVERED)
            (is-eq state STATE-INSPECTED)
        ) ERR-INVALID-STATE)
        (asserts! (is-none (get dispute-raised-by trade)) ERR-ALREADY-DISPUTED)

        ;; Store dispute
        (map-set trade-disputes trade-id {
            raised-by: tx-sender,
            raised-at: stacks-block-height,
            reason: reason,
            resolved: false,
            resolution: none
        })

        ;; Update trade state
        (map-set trades trade-id (merge trade {
            state: STATE-DISPUTED,
            dispute-raised-by: (some tx-sender)
        }))

        (ok true)
    )
)

;; Resolve dispute (by inspector if exists, otherwise by contract owner)
;; @param trade-id: The trade identifier
;; @param refund-to-buyer: If true, refund buyer; if false, pay seller
;; @param resolution: Resolution description
(define-public (resolve-dispute
    (trade-id uint)
    (refund-to-buyer bool)
    (resolution (string-ascii 256)))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (dispute (unwrap! (map-get? trade-disputes trade-id) ERR-NOT-FOUND))
            (inspector-opt (get inspector trade))
        )
        ;; Validations
        (asserts! (is-eq (get state trade) STATE-DISPUTED) ERR-INVALID-STATE)
        (asserts! (not (get resolved dispute)) ERR-INVALID-STATE)

        ;; Check authorization (inspector or contract deployer)
        (asserts! (or
            (match inspector-opt
                inspector-principal (is-eq tx-sender inspector-principal)
                false
            )
            (is-eq tx-sender (as-contract tx-sender))
        ) ERR-NOT-AUTHORIZED)

        ;; Update dispute
        (map-set trade-disputes trade-id (merge dispute {
            resolved: true,
            resolution: (some resolution)
        }))

        ;; Execute resolution
        (if refund-to-buyer
            (refund-buyer trade-id)
            (release-to-seller trade-id)
        )
    )
)

;; Cancel unfunded trade (before funding)
;; @param trade-id: The trade identifier
(define-public (cancel-trade (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
        )
        ;; Validations
        (asserts! (or
            (is-eq tx-sender (get buyer trade))
            (is-eq tx-sender (get seller trade))
        ) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get state trade) STATE-CREATED) ERR-INVALID-STATE)

        ;; Update state
        (map-set trades trade-id (merge trade { state: STATE-CANCELLED }))

        (ok true)
    )
)

;; Timeout refund (if delivery takes too long)
;; @param trade-id: The trade identifier
(define-public (timeout-refund (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
        )
        ;; Validations
        (asserts! (is-eq tx-sender (get buyer trade)) ERR-NOT-AUTHORIZED)
        (asserts! (>= stacks-block-height (get timeout-block trade)) ERR-TIMEOUT-NOT-REACHED)
        (asserts! (or
            (is-eq (get state trade) STATE-FUNDED)
            (is-eq (get state trade) STATE-SHIPPED)
        ) ERR-INVALID-STATE)

        ;; Refund buyer
        (refund-buyer trade-id)
    )
)

;; read only functions
;;

;; Get trade details
;; @param trade-id: The trade identifier
(define-read-only (get-trade (trade-id uint))
    (map-get? trades trade-id)
)

;; Get dispute details
;; @param trade-id: The trade identifier
(define-read-only (get-dispute (trade-id uint))
    (map-get? trade-disputes trade-id)
)

;; Check if user is involved in trade
;; @param user: Principal to check
;; @param trade-id: The trade identifier
(define-read-only (is-user-in-trade (user principal) (trade-id uint))
    (default-to false (map-get? user-trades { user: user, trade-id: trade-id }))
)

;; Get current trade nonce
(define-read-only (get-trade-nonce)
    (var-get trade-nonce)
)

;; Get trade state as string
;; @param trade-id: The trade identifier
(define-read-only (get-trade-state-name (trade-id uint))
    (match (map-get? trades trade-id)
        trade
        (if (is-eq (get state trade) STATE-CREATED)
            (some "CREATED")
            (if (is-eq (get state trade) STATE-FUNDED)
                (some "FUNDED")
                (if (is-eq (get state trade) STATE-SHIPPED)
                    (some "SHIPPED")
                    (if (is-eq (get state trade) STATE-DELIVERED)
                        (some "DELIVERED")
                        (if (is-eq (get state trade) STATE-INSPECTED)
                            (some "INSPECTED")
                            (if (is-eq (get state trade) STATE-COMPLETED)
                                (some "COMPLETED")
                                (if (is-eq (get state trade) STATE-DISPUTED)
                                    (some "DISPUTED")
                                    (if (is-eq (get state trade) STATE-REFUNDED)
                                        (some "REFUNDED")
                                        (if (is-eq (get state trade) STATE-CANCELLED)
                                            (some "CANCELLED")
                                            none
                                        )
                                    )
                                )
                            )
                        )
                    )
                )
            )
        )
        none
    )
)

;; private functions
;;

;; Complete the trade and release funds to seller
(define-private (complete-trade (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (amount (get amount trade))
            (seller (get seller trade))
        )
        ;; Release funds to seller
        (try! (as-contract (stx-transfer? amount tx-sender seller)))

        ;; Update state
        (map-set trades trade-id (merge trade { state: STATE-COMPLETED }))

        (ok true)
    )
)

;; Refund buyer
(define-private (refund-buyer (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (amount (get amount trade))
            (buyer (get buyer trade))
        )
        ;; Refund to buyer
        (try! (as-contract (stx-transfer? amount tx-sender buyer)))

        ;; Update state
        (map-set trades trade-id (merge trade { state: STATE-REFUNDED }))

        (ok true)
    )
)

;; Release funds to seller (used in dispute resolution)
(define-private (release-to-seller (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trades trade-id) ERR-NOT-FOUND))
            (amount (get amount trade))
            (seller (get seller trade))
        )
        ;; Release to seller
        (try! (as-contract (stx-transfer? amount tx-sender seller)))

        ;; Update state
        (map-set trades trade-id (merge trade { state: STATE-COMPLETED }))

        (ok true)
    )
)
