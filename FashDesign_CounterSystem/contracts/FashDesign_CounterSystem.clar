;; Fashion Design Anti-Counterfeiting System
;; A smart contract for authenticating fashion designs and preventing counterfeits

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-verification (err u104))
(define-constant err-already-verified (err u105))
(define-constant err-not-verified (err u106))
(define-constant err-transfer-failed (err u107))

;; Data Variables
(define-data-var design-nonce uint u0)
(define-data-var product-nonce uint u0)
(define-data-var verification-nonce uint u0)

;; Data Maps

;; Store fashion design information
(define-map designs
    uint
    {
        designer: principal,
        design-hash: (buff 32),
        name: (string-ascii 100),
        category: (string-ascii 50),
        timestamp: uint,
        metadata-uri: (string-ascii 256),
        is-active: bool
    }
)

;; Store authorized manufacturers for each design
(define-map authorized-manufacturers
    { design-id: uint, manufacturer: principal }
    { authorized: bool, authorized-at: uint }
)

;; Store individual product information
(define-map products
    uint
    {
        design-id: uint,
        manufacturer: principal,
        product-hash: (buff 32),
        serial-number: (string-ascii 100),
        manufactured-at: uint,
        is-authentic: bool,
        current-owner: principal
    }
)

;; Store verification records
(define-map verifications
    uint
    {
        product-id: uint,
        verifier: principal,
        verified-at: uint,
        verification-result: bool,
        notes: (string-ascii 256)
    }
)

;; Track ownership history
(define-map ownership-history
    { product-id: uint, sequence: uint }
    {
        previous-owner: principal,
        new-owner: principal,
        transferred-at: uint
    }
)

(define-map ownership-sequence uint uint)

;; Designer reputation scores
(define-map designer-reputation
    principal
    { score: uint, total-designs: uint }
)

;; Read-only functions

;; Get design details
(define-read-only (get-design (design-id uint))
    (map-get? designs design-id)
)

;; Check if manufacturer is authorized
(define-read-only (is-manufacturer-authorized (design-id uint) (manufacturer principal))
    (default-to false 
        (get authorized (map-get? authorized-manufacturers { design-id: design-id, manufacturer: manufacturer }))
    )
)

;; Get product details
(define-read-only (get-product (product-id uint))
    (map-get? products product-id)
)

;; Get verification record
(define-read-only (get-verification (verification-id uint))
    (map-get? verifications verification-id)
)

;; Get designer reputation
(define-read-only (get-designer-reputation (designer principal))
    (default-to { score: u0, total-designs: u0 }
        (map-get? designer-reputation designer)
    )
)

;; Get ownership history entry
(define-read-only (get-ownership-record (product-id uint) (sequence uint))
    (map-get? ownership-history { product-id: product-id, sequence: sequence })
)

;; Get current ownership sequence for a product
(define-read-only (get-ownership-sequence (product-id uint))
    (default-to u0 (map-get? ownership-sequence product-id))
)

;; Public functions

;; Register a new fashion design
(define-public (register-design 
    (design-hash (buff 32))
    (name (string-ascii 100))
    (category (string-ascii 50))
    (timestamp uint)
    (metadata-uri (string-ascii 256))
)
    (let
        (
            (design-id (+ (var-get design-nonce) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        ;; Create design record
        (map-set designs design-id
            {
                designer: tx-sender,
                design-hash: design-hash,
                name: name,
                category: category,
                timestamp: timestamp,
                metadata-uri: metadata-uri,
                is-active: true
            }
        )
        
        ;; Update designer reputation
        (let
            (
                (rep (get-designer-reputation tx-sender))
                (current-score (get score rep))
                (current-total (get total-designs rep))
            )
            (map-set designer-reputation tx-sender
                {
                    score: (+ current-score u10),
                    total-designs: (+ current-total u1)
                }
            )
        )
        
        ;; Increment nonce
        (var-set design-nonce design-id)
        (ok design-id)
    )
)

;; Authorize a manufacturer for a design
(define-public (authorize-manufacturer (design-id uint) (manufacturer principal) (timestamp uint))
    (let
        (
            (design (unwrap! (map-get? designs design-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get designer design)) err-unauthorized)
        (asserts! (get is-active design) err-not-found)
        
        (map-set authorized-manufacturers
            { design-id: design-id, manufacturer: manufacturer }
            { authorized: true, authorized-at: timestamp }
        )
        (ok true)
    )
)

;; Revoke manufacturer authorization
(define-public (revoke-manufacturer (design-id uint) (manufacturer principal))
    (let
        (
            (design (unwrap! (map-get? designs design-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get designer design)) err-unauthorized)
        
        (map-delete authorized-manufacturers { design-id: design-id, manufacturer: manufacturer })
        (ok true)
    )
)

;; Manufacture a product (mint)
(define-public (manufacture-product
    (design-id uint)
    (product-hash (buff 32))
    (serial-number (string-ascii 100))
    (timestamp uint)
)
    (let
        (
            (product-id (+ (var-get product-nonce) u1))
            (design (unwrap! (map-get? designs design-id) err-not-found))
        )
        (asserts! (is-manufacturer-authorized design-id tx-sender) err-unauthorized)
        (asserts! (get is-active design) err-not-found)
        
        (map-set products product-id
            {
                design-id: design-id,
                manufacturer: tx-sender,
                product-hash: product-hash,
                serial-number: serial-number,
                manufactured-at: timestamp,
                is-authentic: true,
                current-owner: tx-sender
            }
        )
        
        ;; Initialize ownership sequence
        (map-set ownership-sequence product-id u0)
        
        (var-set product-nonce product-id)
        (ok product-id)
    )
)

;; Verify product authenticity
(define-public (verify-product
    (product-id uint)
    (verification-result bool)
    (timestamp uint)
    (notes (string-ascii 256))
)
    (let
        (
            (verification-id (+ (var-get verification-nonce) u1))
            (product (unwrap! (map-get? products product-id) err-not-found))
        )
        (map-set verifications verification-id
            {
                product-id: product-id,
                verifier: tx-sender,
                verified-at: timestamp,
                verification-result: verification-result,
                notes: notes
            }
        )
        
        (var-set verification-nonce verification-id)
        (ok verification-id)
    )
)

;; Transfer product ownership
(define-public (transfer-product (product-id uint) (new-owner principal) (timestamp uint))
    (let
        (
            (product (unwrap! (map-get? products product-id) err-not-found))
            (current-seq (get-ownership-sequence product-id))
            (new-seq (+ current-seq u1))
        )
        (asserts! (is-eq tx-sender (get current-owner product)) err-unauthorized)
        (asserts! (get is-authentic product) err-invalid-verification)
        
        ;; Record ownership transfer
        (map-set ownership-history
            { product-id: product-id, sequence: new-seq }
            {
                previous-owner: tx-sender,
                new-owner: new-owner,
                transferred-at: timestamp
            }
        )
        
        ;; Update product owner
        (map-set products product-id
            (merge product { current-owner: new-owner })
        )
        
        ;; Update sequence
        (map-set ownership-sequence product-id new-seq)
        
        (ok true)
    )
)

;; Deactivate a design (designer only)
(define-public (deactivate-design (design-id uint))
    (let
        (
            (design (unwrap! (map-get? designs design-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get designer design)) err-unauthorized)
        
        (map-set designs design-id
            (merge design { is-active: false })
        )
        (ok true)
    )
)

;; Report counterfeit product
(define-public (report-counterfeit (product-id uint) (timestamp uint))
    (let
        (
            (product (unwrap! (map-get? products product-id) err-not-found))
        )
        ;; Mark product as non-authentic
        (map-set products product-id
            (merge product { is-authentic: false })
        )
        
        ;; Create verification record
        (let
            (
                (verification-id (+ (var-get verification-nonce) u1))
            )
            (map-set verifications verification-id
                {
                    product-id: product-id,
                    verifier: tx-sender,
                    verified-at: timestamp,
                    verification-result: false,
                    notes: "Counterfeit reported"
                }
            )
            (var-set verification-nonce verification-id)
            (ok verification-id)
        )
    )
)