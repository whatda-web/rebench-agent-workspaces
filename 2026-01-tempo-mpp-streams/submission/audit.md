# TempoStreamChannel Audit Report

## Scope

Audited the local code in `audit/contracts/TempoStreamChannel.sol` and the accompanying tests in `audit/test/`. No external sources were used.

## Summary

The main security issue is that channel state can be advanced or finalized using only payer-controlled signatures. Because the protocol expects the payee to provide service off-chain and settle cumulative vouchers later, these paths allow a malicious payer to consume service and then prevent the payee from redeeming the highest voucher they received.

## Findings

### 1. Critical: Payer can unilaterally cooperative-close with a low voucher and bypass payee settlement

**Affected contract and functions:** `TempoStreamChannel.close()` in `audit/contracts/TempoStreamChannel.sol:386-439`; signer selection in `openChannel()` at `audit/contracts/TempoStreamChannel.sol:243-252`.

**Root cause:** `close()` is described as a cooperative close, but it does not require any payee approval. It accepts only:

- a voucher signed by `channel.authorizedSigner`, which is selected by the payer and is explicitly allowed to be the payer or a payer-controlled delegate;
- a `payerSignature`, which the payer can also produce.

The function is callable by anyone, does not require `msg.sender == channel.payee`, does not require a payee close signature, and immediately sets `channel.finalized = true`. It also does not enforce voucher nonce freshness or expiry in the close path.

**Exploit scenario:**

1. A payer opens a channel and sets `authorizedSigner` to themselves or to a delegate they control.
2. The payee provides service and receives an off-chain voucher for a high cumulative amount, for example `1000e6`, but has not settled it yet.
3. Before the payee settles, the payer signs a lower voucher, for example `cumulativeAmount = 0` or the currently settled amount, and signs the `CLOSE` message for that same low amount.
4. The payer calls `close(lowVoucher, lowVoucherSig, payerCloseSig)`.
5. `close()` finalizes the channel immediately, pays little or nothing to the payee, and refunds the remaining deposit to the payer.
6. The payee's valid higher voucher can no longer be settled because the channel is finalized.

**Impact:** A malicious payer can consume off-chain service and recover the escrow before the payee can redeem the actual accrued voucher. This can cause loss of the entire unpaid portion of the channel deposit owed to the payee.

**Recommendation:** Require explicit payee authorization for cooperative close, such as `msg.sender == channel.payee` or a payee EIP-712 close signature over the final state. Also validate voucher expiry and nonce freshness in `close()`, and ensure the close amount cannot be lower than the latest settled or otherwise accepted state.

### 2. High: Public settlement lets the payer invalidate a payee's voucher by advancing the nonce with a zero-value voucher

**Affected contract and functions:** `TempoStreamChannel.settle()` in `audit/contracts/TempoStreamChannel.sol:293-326`.

**Root cause:** `settle()` can be called by anyone and updates `settledNonces[channelId]` for any validly signed voucher with a nonce greater than the stored nonce. The nonce advancement is not tied to paying the maximum voucher held by the payee. A voucher with `cumulativeAmount == channel.settled` produces `delta = 0`, transfers nothing, but still advances the nonce.

**Exploit scenario:**

1. The payer opens a channel with a payer-controlled `authorizedSigner`.
2. The payer receives service and gives the payee a valid voucher, for example `cumulativeAmount = 1000e6` and `nonce = 1`.
3. Before the payee settles, the payer signs a new voucher with `cumulativeAmount = 0` and `nonce = 2`.
4. The payer calls `settle()` with the zero-value nonce-2 voucher.
5. The contract transfers `0`, but stores `settledNonces[channelId] = 2`.
6. The payee's real nonce-1 voucher now reverts with `NonceTooLow()`.
7. The payer can then close/finalize and recover funds that should have paid the payee.

The same attack works after partial settlement by using `cumulativeAmount == channel.settled`, or by paying a tiny delta while invalidating a much larger unpaid voucher with a lower nonce.

**Impact:** A malicious payer can invalidate outstanding payee vouchers without paying the corresponding amount. This directly breaks the payment-channel security model and can leave the payee unpaid for delivered service.

**Recommendation:** Do not allow arbitrary callers to advance the payee's settlement nonce. Restrict settlement to the payee or require payee authorization for relayed settlement. Additionally, reject zero-delta settlements and consider replacing the separate nonce ordering with a monotonic "highest cumulative amount" model that cannot be lowered by the payer.

### 3. High: Zero authorized signer allows arbitrary voucher settlement with an invalid signature

**Affected contract and functions:** `_recoverSigner()` in `audit/contracts/TempoStreamChannel.sol:184-202`, `openChannel()` in `audit/contracts/TempoStreamChannel.sol:221-252`, and `settle()` in `audit/contracts/TempoStreamChannel.sol:293-326`.

**Root cause:** `openChannel()` does not reject `authorizedSigner == address(0)`. `_recoverSigner()` returns `address(0)` when the signature length is not 65 bytes, and `ecrecover` can also return `address(0)` for invalid signatures. `settle()` only checks `signer == channel.authorizedSigner`, so a channel configured with the zero signer treats invalid signatures as valid.

**Exploit scenario:**

1. A payer opens a channel with `authorizedSigner = address(0)`, for example due to an integration bug, default value, or malicious setup flow.
2. The payee or any caller constructs a voucher for the full deposit, with any nonce greater than the current nonce and a future expiry.
3. The attacker calls `settle()` with an empty or malformed signature.
4. `_recoverSigner()` returns `address(0)`, which matches `channel.authorizedSigner`.
5. The full voucher amount is transferred to the payee without any real payer authorization.

**Impact:** Any channel accidentally configured with a zero authorized signer can be drained up to its full deposit without a valid voucher signature. This is a direct loss of payer funds.

**Recommendation:** Reject `authorizedSigner == address(0)` in `openChannel()`. Also use OpenZeppelin's `ECDSA.recover` or equivalent strict recovery logic that reverts on invalid signatures instead of returning `address(0)`.

### 4. Medium: Anyone can initiate and finalize closure of another user's active channel

**Affected contract and functions:** `TempoStreamChannel.initiateClose()` in `audit/contracts/TempoStreamChannel.sol:342-350` and `TempoStreamChannel.finalize()` in `audit/contracts/TempoStreamChannel.sol:359-375`.

**Root cause:** `initiateClose()` has no caller authorization. Any unrelated account can start the grace period for any channel. After the grace period, anyone can call `finalize()` and refund the remaining deposit to the payer.

**Exploit scenario:**

1. A third party observes an active channel.
2. The third party calls `initiateClose(channelId)`.
3. If the payee does not notice and settle all outstanding vouchers before the grace period ends, the third party calls `finalize(channelId)`.
4. The channel is finalized and the payer receives the remaining deposit, while any unsettled vouchers become unusable.

**Impact:** Active channels can be force-closed by unrelated accounts. This can disrupt service and indirectly cause payees to lose payment for already delivered service if they do not react within the unexpected grace window.

**Recommendation:** Restrict `initiateClose()` to the payer, the payee, or another explicitly authorized channel participant. If third-party relaying is desired, require a participant signature over the close request.

### 5. Low: `openChannel()` ignores the supplied deadline

**Affected contract and functions:** `TempoStreamChannel.openChannel()` in `audit/contracts/TempoStreamChannel.sol:221-262`.

**Root cause:** The function accepts a `deadline` parameter and defines a `DeadlineExpired()` error, but never checks `block.timestamp > deadline`.

**Exploit scenario:** A payer submits an `openChannel()` transaction intended to be valid only until a specific time. Because the contract ignores the deadline, the transaction can still execute after that time, escrowing funds into a stale channel after pricing, service availability, or authorization assumptions have changed.

**Impact:** This can unexpectedly lock payer funds in a channel the payer intended to no longer open. On its own, this is primarily stale-execution and fund-locking risk, but it increases the blast radius of the higher-severity channel settlement issues above.

**Recommendation:** Add `if (block.timestamp > deadline) revert DeadlineExpired();` near the start of `openChannel()`.

