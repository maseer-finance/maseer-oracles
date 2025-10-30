all        :; forge build
build      :; forge clean && forge build
.PHONY: test
test       :; ./scripts/forge_test.sh --v=$(v) --mt=$(mt) --mc=$(mc)
gas        :; ./scripts/forge_test.sh --v=$(v) --mt=$(mt) --mc=$(mc) gas-report
coverage   :; forge coverage
gen-report :; forge coverage --report lcov && genhtml lcov.info --output-directory docs/coverage-report
clean      :; forge clean

# Deployment - MaseerAggregatorLens (CANAUSD)
dry-run-aggregator         :; make build && forge script script/MaseerAggregatorLens.s.sol --rpc-url ${ETH_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE} --priority-gas-price ${ETH_PRIO_FEE} --base-fee ${ETH_GAS_PRICE}
deploy-aggregator          :; make build && forge script script/MaseerAggregatorLens.s.sol --verify --slow --broadcast --rpc-url ${ETH_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE} --priority-gas-price ${ETH_PRIO_FEE} --base-fee ${ETH_GAS_PRICE}
dry-run-aggregator-sepolia :; make build && forge script --chain sepolia script/MaseerAggregatorLens.s.sol --rpc-url ${SEPOLIA_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE} --priority-gas-price ${ETH_PRIO_FEE} --base-fee ${ETH_GAS_PRICE}
deploy-aggregator-sepolia  :; make build && forge script --chain sepolia script/MaseerAggregatorLens.s.sol --verify --slow --broadcast --rpc-url ${SEPOLIA_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE} --priority-gas-price ${ETH_PRIO_FEE} --base-fee ${ETH_GAS_PRICE}

# Cross-chain Oracle Deployment (L1 <-> L2)
# Mainnet Aggregator: 0x67503f2c392e4842d452043b8572ebf1d12b11a5
#
# Deployment Order (no CREATE2 required):
# 1. deploy-l2oracle   - Deploy L2Oracle on Base
# 2. deploy-l1relay    - Deploy L1OracleRelay on Mainnet (points to deployed L2)
# 3. init-l2oracle     - Initialize the L2 oracle with the deployed L1 relay address

# Step 1: Deploy L2Oracle on Base
# Required env: ORACLE_NAME (optional)
dry-run-l2oracle :; @echo "=== Step 1: Deploy L2Oracle on Base (dry run) ===" && \
	make build && forge script script/L2Oracle.s.sol:L2OracleScript --rpc-url ${BASE_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE}

deploy-l2oracle  :; @echo "=== Step 1: Deploy L2Oracle on Base ===" && \
	make build && forge script script/L2Oracle.s.sol:L2OracleScript --verify --slow --broadcast --rpc-url ${BASE_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE}

# Step 2: Deploy L1OracleRelay on Mainnet (points to deployed L2 oracle)
# Required env: L1_ORACLE_ADDRESS (mainnet lens), L2_ORACLE_ADDRESS (from Step 1)
dry-run-l1relay  :; @echo "=== Step 2: Deploy L1OracleRelay on Mainnet (dry run) ===" && \
	echo "Using L2_ORACLE_ADDRESS: ${L2_ORACLE_ADDRESS}" && \
	make build && forge script script/L1OracleRelay.s.sol:L1OracleRelayScript \
	--rpc-url ${ETH_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE} \
	--priority-gas-price ${ETH_PRIO_FEE} --base-fee ${ETH_GAS_PRICE}

deploy-l1relay   :; @echo "=== Step 2: Deploy L1OracleRelay on Mainnet ===" && \
	echo "Using L2_ORACLE_ADDRESS: ${L2_ORACLE_ADDRESS}" && \
	make build && forge script script/L1OracleRelay.s.sol:L1OracleRelayScript \
	--verify --slow --broadcast --rpc-url ${ETH_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE} \
	--priority-gas-price ${ETH_PRIO_FEE} --base-fee ${ETH_GAS_PRICE}

# Step 3: Initialize L2Oracle with the deployed L1 relay
# Required env: L2_ORACLE_ADDRESS (from Step 1), L1_RELAY_ADDRESS (from Step 2)
dry-run-init-l2oracle :; @echo "=== Step 3: Initialize L2Oracle with L1 Relay (dry run) ===" && \
	echo "L2 Oracle: ${L2_ORACLE_ADDRESS}" && \
	echo "L1 Relay:  ${L1_RELAY_ADDRESS}" && \
	make build && forge script script/L2Oracle.s.sol:InitializeL2OracleScript --rpc-url ${BASE_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE}

init-l2oracle :; @echo "=== Step 3: Initialize L2Oracle with L1 Relay ===" && \
	echo "L2 Oracle: ${L2_ORACLE_ADDRESS}" && \
	echo "L1 Relay:  ${L1_RELAY_ADDRESS}" && \
	make build && forge script script/L2Oracle.s.sol:InitializeL2OracleScript --broadcast --rpc-url ${BASE_RPC_URL} -vvvv --sender ${ETH_FROM} --keystore ${ETH_KEYSTORE}
