# Peer-to-Peer Insurance Pool Smart Contract

A decentralized insurance system built on the Stacks blockchain where participants pool funds and vote on claims democratically.

## Overview

This smart contract enables the creation of peer-to-peer insurance pools where members contribute premiums to a shared fund and collectively vote on insurance claims. The system operates without traditional insurance intermediaries, relying on community governance and blockchain transparency.

## Features

- **Decentralized Pool Creation**: Anyone can create insurance pools with custom parameters
- **Democratic Claim Voting**: Members vote on claims based on their contribution weight
- **Transparent Fund Management**: All transactions and votes are recorded on-chain
- **Flexible Premium Structure**: Pool creators set premium amounts and coverage limits
- **Evidence-Based Claims**: Claims require evidence hashes for verification
- **Time-Bounded Voting**: Claims have defined voting periods for timely resolution

## Technical Specifications

### Constants

- **Voting Period**: 144 blocks (~24 hours)
- **Minimum Approval**: 60% of weighted votes required
- **Minimum Pool Members**: 3 active members required
- **Maximum Claim Amount**: 1,000 STX
- **Block Time Assumption**: 10 minutes per block

### Key Data Structures

#### Pool Structure
```clarity
{
  name: string-ascii 50,
  description: string-ascii 200,
  premium-amount: uint,
  max-coverage: uint,
  total-fund: uint,
  member-count: uint,
  active: bool,
  created-at: uint,
  creator: principal
}
```

#### Claim Structure
```clarity
{
  pool-id: uint,
  claimant: principal,
  amount: uint,
  description: string-ascii 500,
  evidence-hash: string-ascii 64,
  created-at: uint,
  voting-end: uint,
  votes-for: uint,
  votes-against: uint,
  total-votes: uint,
  status: string-ascii 20,
  paid-at: optional uint
}
```

## Main Functions

### Pool Management

#### `create-pool`
Creates a new insurance pool with specified parameters.

**Parameters:**
- `name`: Pool name (max 50 characters)
- `description`: Pool description (max 200 characters)
- `premium-amount`: Required premium in microSTX
- `max-coverage`: Maximum claim amount in microSTX

**Returns:** Pool ID on success

#### `join-pool`
Join an existing insurance pool by paying the required premium.

**Parameters:**
- `pool-id`: ID of the pool to join

**Requirements:**
- Pool must be active
- User must not already be a member
- Must transfer premium amount to contract

#### `pay-premium`
Pay additional premiums to maintain active membership.

**Parameters:**
- `pool-id`: ID of the pool

**Effect:** Increases member's voting weight and pool fund

#### `leave-pool`
Deactivate membership in a pool.

**Parameters:**
- `pool-id`: ID of the pool to leave

**Note:** Does not return paid premiums

### Claims Management

#### `submit-claim`
Submit an insurance claim for review and voting.

**Parameters:**
- `pool-id`: Pool ID where claim is submitted
- `amount`: Claim amount in microSTX
- `description`: Detailed claim description (max 500 characters)
- `evidence-hash`: Hash of supporting evidence (64 characters)

**Requirements:**
- Must be active pool member
- Amount must not exceed pool fund or max coverage
- Pool must have minimum required members

#### `vote-on-claim`
Vote to approve or reject a pending claim.

**Parameters:**
- `claim-id`: ID of the claim to vote on
- `approve`: Boolean (true = approve, false = reject)

**Voting Weight:** Base weight of 1 plus total premiums paid
**Restrictions:** One vote per member per claim

#### `finalize-claim`
Close voting period and determine claim outcome.

**Parameters:**
- `claim-id`: ID of the claim to finalize

**Requirements:**
- Voting period must have ended
- Claim must be in pending status

**Outcome:** Status changes to "approved" or "rejected" based on vote percentage

#### `process-payout`
Execute payment for approved claims.

**Parameters:**
- `claim-id`: ID of the approved claim

**Requirements:**
- Claim must be approved
- Pool must have sufficient funds
- Claim must not already be paid

### Read-Only Functions

#### Information Retrieval
- `get-pool-info(pool-id)`: Get complete pool information
- `get-member-info(pool-id, member)`: Get member details
- `get-claim-info(claim-id)`: Get claim details
- `get-vote-info(claim-id, voter)`: Get individual vote information
- `get-counters()`: Get current pool and claim counters

#### Status Checking
- `is-voting-active(claim-id)`: Check if claim voting is still open
- `get-pool-stats(pool-id)`: Get pool financial statistics

### Administrative Functions

#### `pause-pool`
Emergency pause pool operations (creator or contract owner only).

#### `reactivate-pool`
Reactivate a paused pool (creator or contract owner only).

## Error Codes

| Code | Description |
|------|-------------|
| u100 | Unauthorized access |
| u101 | Pool not found |
| u102 | Already a pool member |
| u103 | Not a pool member |
| u104 | Insufficient funds |
| u105 | Claim not found |
| u106 | Already voted on claim |
| u107 | Voting period closed |
| u108 | Claim not approved |
| u109 | Claim already paid |
| u110 | Invalid amount |
| u111 | Pool inactive |
| u112 | Minimum members not met |
| u113 | Invalid input parameters |