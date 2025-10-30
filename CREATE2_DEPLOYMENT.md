# CREATE2 Deployment Guide

This guide explains how to deploy the cross-chain oracle system using CREATE2 for deterministic addresses, solving the circular dependency between L1OracleRelay and L2Oracle.

## Why CREATE2?

Both contracts need each other's addresses at deployment:
- L2Oracle needs L1OracleRelay address (immutable)
- L1OracleRelay needs L2Oracle address (immutable)

CREATE2 allows us to predict the L1OracleRelay address before deployment, breaking this circular dependency.

## Prerequisites

Set up your environment variables:

```bash
# Required for all steps
export L1_ORACLE_ADDRESS=<MaseerAggregatorLens_address>
export DEPLOYER_ADDRESS=<your_deployer_address>

# Optional
export ORACLE_NAME="CANA/USD@Maseer"
export MIN_GAS_LIMIT=200000
```

## Deployment Steps

### Step 1: Predict L1OracleRelay Address

First, predict what address the L1OracleRelay will have when deployed with CREATE2:

```bash
forge script script/DeployWithCreate2.s.sol:PredictL1RelayAddress \
  --rpc-url mainnet
```

**Important**: Save the predicted address shown in the output. You'll need it for Step 2.

Example output:
```
********* Predicted L1OracleRelay Address *********
Address: 0x1234567890123456789012345678901234567890
```

### Step 2: Deploy L2Oracle on Base

Deploy the L2Oracle on Base using the predicted L1OracleRelay address:

```bash
export L1_RELAY_ADDRESS=<predicted_address_from_step_1>

forge script script/DeployWithCreate2.s.sol:DeployL2Oracle \
  --rpc-url base \
  --broadcast \
  --verify
```

**Save the deployed L2Oracle address** from the output.

### Step 3: Deploy L1OracleRelay on Mainnet

Deploy the L1OracleRelay using CREATE2 with the same salt from Step 1:

```bash
export L2_ORACLE_ADDRESS=<deployed_l2_oracle_address_from_step_2>

forge script script/DeployWithCreate2.s.sol:DeployL1RelayCreate2 \
  --rpc-url mainnet \
  --broadcast \
  --verify
```

The script will:
1. Compute the CREATE2 address (should match Step 1 prediction)
2. Deploy using CREATE2
3. Verify the deployed address matches the prediction
4. Verify the L2Oracle has the correct L1 relay address

## Verification

After deployment, verify the configuration:

### Check L1OracleRelay (Mainnet)

```bash
# Verify L1OracleRelay configuration
cast call $L1_RELAY_ADDRESS "l1Oracle()(address)" --rpc-url mainnet
cast call $L1_RELAY_ADDRESS "l2Oracle()(address)" --rpc-url mainnet
cast call $L1_RELAY_ADDRESS "minGasLimit()(uint32)" --rpc-url mainnet
```

### Check L2Oracle (Base)

```bash
# Verify L2Oracle configuration
cast call $L2_ORACLE_ADDRESS "l1Relay()(address)" --rpc-url base
cast call $L2_ORACLE_ADDRESS "description()(string)" --rpc-url base
```

### Critical Verification

Ensure the addresses match:
```bash
# L1OracleRelay.l2Oracle() should equal L2Oracle address
cast call $L1_RELAY_ADDRESS "l2Oracle()(address)" --rpc-url mainnet

# L2Oracle.l1Relay() should equal L1OracleRelay address
cast call $L2_ORACLE_ADDRESS "l1Relay()(address)" --rpc-url base
```

Both should match the deployed addresses.

## Usage

### Relay Price Updates

Anyone can call the relay function to send price updates:

```bash
# Send a price update from L1 to L2
cast send $L1_RELAY_ADDRESS "relayPrice()" \
  --value 0.001ether \
  --rpc-url mainnet \
  --private-key $PRIVATE_KEY
```

The update will propagate to Base in 1-3 minutes.

### Monitor Events

Watch for relay events on mainnet:

```bash
cast logs --address $L1_RELAY_ADDRESS \
  "PriceRelayed(uint80,int256,uint256,uint32)" \
  --rpc-url mainnet
```

Watch for price updates on Base:

```bash
cast logs --address $L2_ORACLE_ADDRESS \
  "PriceUpdated(uint80,int256,uint256)" \
  --rpc-url base
```

### Read Prices on Base

```bash
# Get latest round data
cast call $L2_ORACLE_ADDRESS \
  "latestRoundData()(uint80,int256,uint256,uint256,uint80)" \
  --rpc-url base
```

## Understanding the Salt

The deployment uses a deterministic salt:
```solidity
bytes32 public constant SALT = keccak256("MASEER_L1_ORACLE_RELAY_V1");
```

This ensures:
1. The same bytecode + salt + deployer = same address
2. Predictable addresses across different chains if needed
3. Version control (change salt for v2, v3, etc.)

## Troubleshooting

### Addresses Don't Match

If the deployed L1OracleRelay address doesn't match the prediction:
- Verify you used the exact same configuration in Steps 1 and 3
- Check that `L1_ORACLE_ADDRESS`, `L2_ORACLE_ADDRESS`, and `MIN_GAS_LIMIT` are identical
- Ensure the deployer address is the same

### "UnauthorizedL1Sender" on L2

If the L2Oracle rejects updates:
- Verify `L2Oracle.l1Relay()` returns the correct L1OracleRelay address
- Check that you deployed with the predicted address from Step 1

### Redeploy Needed

To redeploy with a different configuration:
1. Change the salt in the script (e.g., `MASEER_L1_ORACLE_RELAY_V2`)
2. Start from Step 1 again
3. Deploy both contracts with the new salt

## Complete Example

```bash
# Step 1: Predict address
export L1_ORACLE_ADDRESS=0xYourMaseerAggregatorLens
export DEPLOYER_ADDRESS=0xYourDeployerAddress

forge script script/DeployWithCreate2.s.sol:PredictL1RelayAddress \
  --rpc-url mainnet

# Output: Predicted Address: 0x1234...

# Step 2: Deploy L2Oracle on Base
export L1_RELAY_ADDRESS=0x1234...

forge script script/DeployWithCreate2.s.sol:DeployL2Oracle \
  --rpc-url base \
  --broadcast \
  --verify

# Output: Deployed L2Oracle: 0x5678...

# Step 3: Deploy L1OracleRelay on Mainnet
export L2_ORACLE_ADDRESS=0x5678...

forge script script/DeployWithCreate2.s.sol:DeployL1RelayCreate2 \
  --rpc-url mainnet \
  --broadcast \
  --verify

# Verification
cast call 0x1234... "l2Oracle()(address)" --rpc-url mainnet
# Should return: 0x5678...

cast call 0x5678... "l1Relay()(address)" --rpc-url base
# Should return: 0x1234...

# Test relay
cast send 0x1234... "relayPrice()" \
  --value 0.001ether \
  --rpc-url mainnet \
  --private-key $PRIVATE_KEY
```

## Network Configuration

### Mainnet
- **L1CrossDomainMessenger**: `0x866E82a600A1414e583f7F13623F1aC5d58b0Afa`
- **MaseerAggregatorLens**: `<your_oracle_address>`
- **L1OracleRelay**: `<predicted_in_step_1>`

### Base
- **L2CrossDomainMessenger**: `0x4200000000000000000000000000000000000007`
- **L2Oracle**: `<deployed_in_step_2>`

## Security Notes

1. **Immutable Configuration**: All addresses are set at deployment and cannot be changed
2. **Deterministic Addresses**: CREATE2 ensures predictable addresses
3. **No Admin Keys**: Both contracts are fully permissionless
4. **Cross-Chain Verification**: L2Oracle verifies messages come from authorized L1 relay

## Resources

- [EIP-1014: CREATE2](https://eips.ethereum.org/EIPS/eip-1014)
- [Optimism Cross-Domain Messaging](https://docs.optimism.io/app-developers/bridging/messaging)
- [Base Documentation](https://docs.base.org/)
