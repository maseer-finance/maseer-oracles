# Cross-Chain Oracle Deployment Guide

This guide explains how to deploy the L1OracleRelay and L2Oracle contracts to bridge oracle data from Ethereum mainnet to Base L2.

## Architecture

```
Mainnet (L1):
  MaseerAggregatorLens → L1OracleRelay → L1CrossDomainMessenger (0x866E82a600A1414e583f7F13623F1aC5d58b0Afa)

Base (L2):
  L2CrossDomainMessenger (0x4200000000000000000000000000000000000007) → L2Oracle
```

## Circular Dependency Challenge

Both contracts have immutable references to each other:
- `L2Oracle` needs the `L1OracleRelay` address at deployment
- `L1OracleRelay` needs the `L2Oracle` address at deployment

### Solution: Use CREATE2

Deploy `L1OracleRelay` using CREATE2 to predict its address before deploying `L2Oracle`.

## Deployment Steps

### Option 1: Using CREATE2 (Recommended)

#### Step 1: Calculate L1OracleRelay Address

Use CREATE2 to predict the L1OracleRelay address before deploying:

```bash
# Use a CREATE2 factory or calculate the address
# Formula: keccak256(0xff ++ deployerAddress ++ salt ++ keccak256(bytecode))
```

Tools:
- [CREATE2 Calculator](https://github.com/mds1/create2crunch)
- Foundry's `computeCreate2Address`

#### Step 2: Deploy L2Oracle on Base

```bash
export L1_RELAY_ADDRESS=<predicted_l1_relay_address>
export ORACLE_NAME="CANA/USD@Maseer"

forge script script/L2Oracle.s.sol:L2OracleScript \
  --rpc-url base \
  --broadcast \
  --verify
```

#### Step 3: Deploy L1OracleRelay on Mainnet using CREATE2

Deploy L1OracleRelay with the same salt used in Step 1:

```bash
export L1_ORACLE_ADDRESS=<maseer_aggregator_lens_address>
export L2_ORACLE_ADDRESS=<deployed_l2_oracle_address>
export MIN_GAS_LIMIT=200000
# Use CREATE2 factory with the same salt
forge script script/L1OracleRelay.s.sol:L1OracleRelayScript \
  --rpc-url mainnet \
  --broadcast \
  --verify
```

Verify the deployed address matches the predicted address from Step 1.

### Option 2: Deploy-Verify-Redeploy

If CREATE2 is not available or preferred:

#### Step 1: Deploy L2Oracle with Placeholder

Deploy L2Oracle with a temporary L1 relay address (can be any non-zero address):

```bash
export L1_RELAY_ADDRESS=0x0000000000000000000000000000000000000001
export ORACLE_NAME="CANA/USD@Maseer"

forge script script/L2Oracle.s.sol:L2OracleScript \
  --rpc-url base \
  --broadcast \
  --verify
```

Save the deployed L2Oracle address.

#### Step 2: Deploy L1OracleRelay

```bash
export L1_ORACLE_ADDRESS=<maseer_aggregator_lens_address>
export L2_ORACLE_ADDRESS=<deployed_l2_oracle_address>
export MIN_GAS_LIMIT=200000

forge script script/L1OracleRelay.s.sol:L1OracleRelayScript \
  --rpc-url mainnet \
  --broadcast \
  --verify
```

Save the deployed L1OracleRelay address.

#### Step 3: Redeploy L2Oracle with Correct Address

Now redeploy L2Oracle with the actual L1OracleRelay address:

```bash
export L1_RELAY_ADDRESS=<deployed_l1_relay_address>
export ORACLE_NAME="CANA/USD@Maseer"

forge script script/L2Oracle.s.sol:L2OracleScript \
  --rpc-url base \
  --broadcast \
  --verify
```

#### Step 4: Update L1OracleRelay (if needed)

Since L1OracleRelay's `l2Oracle` is immutable, you would need to redeploy it as well if the L2Oracle address changed. Alternatively, use Option 1 (CREATE2) to avoid this issue.

## Environment Variables

### For L2Oracle Deployment

| Variable | Required | Description | Default |
|----------|----------|-------------|---------|
| `L1_RELAY_ADDRESS` | Yes | Address of L1OracleRelay on mainnet | - |
| `ORACLE_NAME` | No | Name/description of the oracle | "CANA/USD@Maseer" |

### For L1OracleRelay Deployment

| Variable | Required | Description | Default |
|----------|----------|-------------|---------|
| `L1_ORACLE_ADDRESS` | Yes | Address of MaseerAggregatorLens | - |
| `L2_ORACLE_ADDRESS` | Yes | Address of L2Oracle on Base | - |
| `MIN_GAS_LIMIT` | No | Gas limit for L2 execution | 200000 |
## Verification

After deployment, verify the setup:

### On Mainnet

```bash
# Check L1OracleRelay configuration
cast call $L1_RELAY_ADDRESS "l1Oracle()(address)" --rpc-url mainnet
cast call $L1_RELAY_ADDRESS "messenger()(address)" --rpc-url mainnet
cast call $L1_RELAY_ADDRESS "l2Oracle()(address)" --rpc-url mainnet
cast call $L1_RELAY_ADDRESS "minGasLimit()(uint32)" --rpc-url mainnet
```

### On Base

```bash
# Check L2Oracle configuration
cast call $L2_ORACLE_ADDRESS "messenger()(address)" --rpc-url base
cast call $L2_ORACLE_ADDRESS "l1Relay()(address)" --rpc-url base
cast call $L2_ORACLE_ADDRESS "description()(string)" --rpc-url base
cast call $L2_ORACLE_ADDRESS "decimals()(uint8)" --rpc-url base
```

Verify:
- `L1OracleRelay.l2Oracle()` equals the deployed L2Oracle address
- `L2Oracle.l1Relay()` equals the deployed L1OracleRelay address

## Usage

### Relaying Price Updates

Anyone can call the relay function to send price updates from L1 to L2:

```bash
# Estimate gas cost for L2 execution
cast estimate --value 0.001ether $L1_RELAY_ADDRESS "relayPrice()" --rpc-url mainnet

# Send price update
cast send $L1_RELAY_ADDRESS "relayPrice()" \
  --value 0.001ether \
  --rpc-url mainnet \
  --private-key $PRIVATE_KEY
```

The message will take approximately 1-3 minutes to propagate from L1 to L2.

### Reading Price Data on Base

The L2Oracle implements the standard Chainlink `AggregatorV3Interface`:

```solidity
// Get latest price
(
    uint80 roundId,
    int256 answer,
    uint256 startedAt,
    uint256 updatedAt,
    uint80 answeredInRound
) = L2Oracle(l2OracleAddress).latestRoundData();

// Get historical price
(
    uint80 roundId,
    int256 answer,
    uint256 startedAt,
    uint256 updatedAt,
    uint80 answeredInRound
) = L2Oracle(l2OracleAddress).getRoundData(specificRoundId);
```

Or via CLI:

```bash
cast call $L2_ORACLE_ADDRESS "latestRoundData()(uint80,int256,uint256,uint256,uint80)" --rpc-url base
```

## Contract Addresses

### Mainnet
- **MaseerAggregatorLens**: `<to_be_filled>`
- **L1CrossDomainMessenger**: `0x866E82a600A1414e583f7F13623F1aC5d58b0Afa` (Base mainnet)
- **L1OracleRelay**: `<to_be_filled>`

### Base
- **L2CrossDomainMessenger**: `0x4200000000000000000000000000000000000007` (predeploy)
- **L2Oracle**: `<to_be_filled>`

## Security Considerations

1. **Immutable Configuration**: Both contracts have immutable addresses, making them trustless but requiring careful deployment
2. **Cross-Domain Message Verification**: L2Oracle verifies messages come from the authorized L1 relay via the L2CrossDomainMessenger
3. **Permissionless Updates**: Anyone can trigger price relays, but only authorized messages from L1 are accepted on L2
4. **Gas Costs**: L1→L2 messages require ETH for L2 gas execution (paid on L1)

## Troubleshooting

### "UnauthorizedL1Sender" error on L2
- Verify `L2Oracle.l1Relay()` matches the actual L1OracleRelay address
- Check that the message is coming through the correct L2CrossDomainMessenger

### Message not appearing on L2
- Wait 1-3 minutes for propagation
- Verify sufficient gas was provided for L2 execution
- Check Base block explorer for the cross-domain message

### "InvalidAddress" during deployment
- Ensure all environment variables are set correctly
- Verify addresses are checksummed

## Additional Resources

- [Optimism/Base Cross-Domain Messaging](https://docs.optimism.io/app-developers/bridging/messaging)
- [Base Contract Addresses](https://docs.base.org/chain/base-contracts)
- [Chainlink AggregatorV3Interface](https://docs.chain.link/data-feeds/api-reference)
