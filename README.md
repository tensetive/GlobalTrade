# GlobalTrade

A robust escrow protocol for international tokenized trade, securing large payments until successful delivery and inspection via multi-party confirmation on the Stacks blockchain.

## Overview

GlobalTrade is a comprehensive smart contract solution designed for secure international trade transactions. It implements a multi-party escrow system that protects both buyers and sellers through a structured workflow with optional third-party inspection, dispute resolution mechanisms, and timeout protections.

## Features

- **Multi-Party Escrow**: Secure fund holding with buyer, seller, and optional inspector roles
- **State-Managed Workflow**: Nine distinct trade states tracking the complete lifecycle from creation to completion
- **Third-Party Inspection**: Optional inspector role for quality assurance and verification
- **Dispute Resolution**: Built-in dispute mechanism with arbitration by inspectors or contract authority
- **Timeout Protection**: Automatic refund capability if delivery timelines are not met
- **Dual Confirmation**: Requires both buyer and seller confirmation before fund release
- **Transaction Tracking**: Comprehensive mapping of all trades per user for audit trails
- **Blockchain Security**: Leverages Stacks blockchain immutability and STX token transfers

## Technical Specifications

- **Blockchain**: Stacks
- **Language**: Clarity (Version 3)
- **Token**: STX (microSTX denomination)
- **Minimum Timeout**: 144 blocks (approximately 24 hours)
- **Maximum Description Length**: 256 ASCII characters
- **Maximum Dispute Reason Length**: 512 ASCII characters
- **Maximum Resolution Length**: 256 ASCII characters

## Trade States

The contract manages trades through the following states:

| State | Code | Description |
|-------|------|-------------|
| CREATED | 0 | Trade agreement created, awaiting funding |
| FUNDED | 1 | Buyer has deposited escrow funds |
| SHIPPED | 2 | Seller has marked goods as shipped |
| DELIVERED | 3 | Buyer has confirmed delivery receipt |
| INSPECTED | 4 | Inspector has verified goods (if applicable) |
| COMPLETED | 5 | Trade successfully completed, funds released to seller |
| DISPUTED | 6 | Dispute raised, awaiting resolution |
| REFUNDED | 7 | Funds returned to buyer |
| CANCELLED | 8 | Trade cancelled before funding |

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller not authorized for this action |
| u101 | ERR-ALREADY-EXISTS | Resource already exists |
| u102 | ERR-NOT-FOUND | Trade or resource not found |
| u103 | ERR-INVALID-STATE | Invalid state for requested operation |
| u104 | ERR-INSUFFICIENT-FUNDS | Insufficient funds for operation |
| u105 | ERR-INVALID-AMOUNT | Amount must be greater than zero |
| u106 | ERR-ALREADY-CONFIRMED | Party has already confirmed |
| u107 | ERR-ALREADY-DISPUTED | Trade already has active dispute |
| u108 | ERR-TIMEOUT-NOT-REACHED | Timeout period not yet reached |
| u109 | ERR-INVALID-INSPECTOR | Inspector not valid or not set |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v1.0.0 or higher)
- [Node.js](https://nodejs.org/) (v14 or higher, optional for testing)
- Stacks wallet for deployment

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd GlobalTrade
```

2. Navigate to the contract directory:
```bash
cd GlobalTrade_contract
```

3. Verify contract syntax:
```bash
clarinet check
```

4. Run tests (if available):
```bash
clarinet test
```

## Usage Examples

### Creating a Trade

Create a new trade escrow with buyer, seller, amount, and optional inspector:

```clarity
;; Create trade without inspector
(contract-call? .GlobalTrade create-trade
    'ST1SELLER123...  ;; seller principal
    u1000000000      ;; 1000 STX (in microSTX)
    u288             ;; ~48 hours timeout
    "Computer hardware shipment from China"  ;; description
    none             ;; no inspector
)

;; Create trade with inspector
(contract-call? .GlobalTrade create-trade
    'ST1SELLER123...
    u5000000000      ;; 5000 STX
    u1440            ;; ~10 days timeout
    "Industrial machinery import"
    (some 'ST1INSPECTOR123...)  ;; inspector principal
)
```

### Funding the Trade

Buyer deposits funds into escrow:

```clarity
(contract-call? .GlobalTrade fund-trade u1)  ;; trade-id
```

### Trade Workflow

**Seller marks goods as shipped:**
```clarity
(contract-call? .GlobalTrade mark-shipped u1)
```

**Buyer confirms delivery:**
```clarity
(contract-call? .GlobalTrade mark-delivered u1)
```

**Inspector confirms inspection (if applicable):**
```clarity
(contract-call? .GlobalTrade confirm-inspection u1)
```

**Both parties confirm to release funds:**
```clarity
;; Buyer confirms satisfaction
(contract-call? .GlobalTrade buyer-confirm u1)

;; Seller confirms delivery completion
(contract-call? .GlobalTrade seller-confirm u1)
;; Funds automatically released after both confirmations
```

### Dispute Management

**Raising a dispute:**
```clarity
(contract-call? .GlobalTrade raise-dispute
    u1  ;; trade-id
    "Goods received damaged, packaging compromised during shipping"
)
```

**Resolving a dispute (inspector or contract authority):**
```clarity
(contract-call? .GlobalTrade resolve-dispute
    u1     ;; trade-id
    true   ;; refund-to-buyer (true = refund, false = pay seller)
    "Inspection confirmed damage, buyer refund approved"
)
```

### Timeout Refund

Request refund after timeout period:

```clarity
(contract-call? .GlobalTrade timeout-refund u1)
```

### Cancelling Unfunded Trade

Cancel before funding:

```clarity
(contract-call? .GlobalTrade cancel-trade u1)
```

## Contract Functions

### Public Functions

#### create-trade
Creates a new trade escrow agreement.

**Parameters:**
- `seller` (principal): The seller's principal address
- `amount` (uint): Escrow amount in microSTX
- `timeout-blocks` (uint): Number of blocks before timeout (minimum 144)
- `description` (string-ascii 256): Trade description
- `inspector` (optional principal): Optional third-party inspector

**Returns:** `(ok trade-id)` or error

**Authorization:** Any principal (becomes buyer)

---

#### fund-trade
Deposits escrow funds to the contract.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** `(ok true)` or error

**Authorization:** Buyer only

**State Transition:** CREATED → FUNDED

---

#### mark-shipped
Seller marks goods as shipped.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** `(ok true)` or error

**Authorization:** Seller only

**State Transition:** FUNDED → SHIPPED

---

#### mark-delivered
Buyer confirms receipt of goods.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** `(ok true)` or error

**Authorization:** Buyer only

**State Transition:** SHIPPED → DELIVERED

---

#### confirm-inspection
Inspector confirms inspection results.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** `(ok true)` or error

**Authorization:** Inspector only (must be set)

**State Transition:** DELIVERED → INSPECTED

---

#### buyer-confirm
Buyer confirms satisfaction and approves payment release.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** `(ok true)` or error

**Authorization:** Buyer only

**Note:** Automatically completes trade if seller has also confirmed

---

#### seller-confirm
Seller confirms delivery conditions are met.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** `(ok true)` or error

**Authorization:** Seller only

**Note:** Automatically completes trade if buyer has also confirmed

---

#### raise-dispute
Raises a dispute for arbitration.

**Parameters:**
- `trade-id` (uint): The trade identifier
- `reason` (string-ascii 512): Detailed dispute reason

**Returns:** `(ok true)` or error

**Authorization:** Buyer or seller

**State Transition:** FUNDED/SHIPPED/DELIVERED/INSPECTED → DISPUTED

---

#### resolve-dispute
Resolves an active dispute.

**Parameters:**
- `trade-id` (uint): The trade identifier
- `refund-to-buyer` (bool): If true, refunds buyer; if false, pays seller
- `resolution` (string-ascii 256): Resolution description

**Returns:** `(ok true)` or error

**Authorization:** Inspector (if set) or contract deployer

**State Transition:** DISPUTED → COMPLETED or REFUNDED

---

#### cancel-trade
Cancels an unfunded trade.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** `(ok true)` or error

**Authorization:** Buyer or seller

**State Transition:** CREATED → CANCELLED

---

#### timeout-refund
Refunds buyer after timeout period expires.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** `(ok true)` or error

**Authorization:** Buyer only

**Requirements:** Current block height >= timeout block, trade in FUNDED or SHIPPED state

**State Transition:** FUNDED/SHIPPED → REFUNDED

---

### Read-Only Functions

#### get-trade
Retrieves complete trade information.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** Trade data or none

---

#### get-dispute
Retrieves dispute information.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** Dispute data or none

---

#### is-user-in-trade
Checks if a user is involved in a trade.

**Parameters:**
- `user` (principal): Principal to check
- `trade-id` (uint): The trade identifier

**Returns:** `true` or `false`

---

#### get-trade-nonce
Returns the current trade counter.

**Returns:** Current nonce (uint)

---

#### get-trade-state-name
Returns human-readable state name.

**Parameters:**
- `trade-id` (uint): The trade identifier

**Returns:** State name string or none

---

## Deployment Guide

### Local Development (Devnet)

1. Start Clarinet console:
```bash
clarinet console
```

2. Deploy and interact with contract:
```clarity
(contract-call? .GlobalTrade create-trade ...)
```

### Testnet Deployment

1. Configure testnet settings in `settings/Testnet.toml`

2. Deploy contract:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. Verify deployment on [Stacks Explorer](https://explorer.stacks.co/?chain=testnet)

### Mainnet Deployment

1. Configure mainnet settings in `settings/Mainnet.toml`

2. Review and audit contract thoroughly

3. Deploy to mainnet:
```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

4. Verify deployment on [Stacks Explorer](https://explorer.stacks.co/?chain=mainnet)

**Important:** Mainnet deployment is irreversible. Ensure thorough testing on devnet and testnet first.

## Security Notes

### Best Practices

1. **Amount Validation**: Always verify amounts are in microSTX (1 STX = 1,000,000 microSTX)

2. **Timeout Configuration**: Set realistic timeout periods considering international shipping:
   - Minimum: 144 blocks (~24 hours)
   - Recommended: 1440-4320 blocks (~10-30 days for international trade)

3. **Inspector Selection**: Choose neutral, trusted third parties for high-value trades

4. **Dispute Resolution**: Document all communications off-chain for dispute evidence

5. **State Verification**: Always check trade state before operations using `get-trade`

### Security Considerations

- **Fund Safety**: Funds are held by the contract and can only be released through defined workflows
- **No Reentrancy**: Clarity's design prevents reentrancy attacks
- **Authorization Checks**: All state-changing functions verify caller authorization
- **Timeout Protection**: Buyers can recover funds if sellers fail to deliver within timeout
- **Immutable History**: All trade actions are permanently recorded on-chain

### Known Limitations

1. **No Partial Payments**: The contract does not support partial fund releases or milestone payments

2. **Single Dispute**: Each trade can only have one dispute raised; resolution is final

3. **No Cancellation After Funding**: Once funded, trades can only be completed, disputed, or timed out

4. **Inspector Authority**: Inspectors have significant power in dispute resolution; choose carefully

5. **Block Time Variance**: Timeout calculations are based on block height, which may vary

### Audit Recommendations

Before mainnet deployment with significant funds, consider:

- Professional smart contract audit
- Formal verification of critical functions
- Extensive testnet testing with real-world scenarios
- Multi-signature control for dispute resolution authority
- Insurance or bonding for high-value trades

## License

This contract is provided as-is for educational and commercial purposes. Review thoroughly before production use.

## Contributing

Contributions, suggestions, and feedback are welcome. Please ensure all changes include:
- Comprehensive testing
- Updated documentation
- Security impact assessment

## Support

For issues, questions, or feature requests, please open an issue in the repository or contact the development team.

---

**Version**: 1.0.0
**Last Updated**: 2024
**Blockchain**: Stacks
**Language**: Clarity 3
