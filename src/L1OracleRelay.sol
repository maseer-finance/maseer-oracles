// SPDX-License-Identifier: BUSL-1.1
// Copyright (c) 2025 Maseer LTD
//
// This file is subject to the Business Source License 1.1.
// You may not use this file except in compliance with the License.
//
// You may obtain a copy of the License at:
// https://github.com/maseer-finance/maseer-oracles/blob/master/LICENSE
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
pragma solidity ^0.8.28;

interface AggregatorV3Interface {
    function latestRoundData()
        external
        view
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        );
}

interface IL1CrossDomainMessenger {
    function sendMessage(
        address _target,
        bytes memory _message,
        uint32 _minGasLimit
    ) external payable;
}

/**
 * @title L1OracleRelay
 * @notice Relays oracle price data from L1 mainnet to Base L2
 * @dev Reads data from MaseerAggregatorLens and sends it to Base via L1CrossDomainMessenger
 *
 * Architecture:
 * L1: MaseerAggregatorLens -> L1OracleRelay -> L1CrossDomainMessenger
 * L2: L2CrossDomainMessenger -> L2Oracle (stores data)
 *
 * Key Features:
 * - Fully permissionless (anyone can trigger updates)
 * - Immutable configuration (trustless)
 * - Fixed gas limit for L2 execution
 * - Emits events for monitoring
 */
contract L1OracleRelay {
    /// @notice Thrown when an invalid address (zero address) is provided
    error InvalidAddress();

    /// @notice Thrown when an invalid gas limit (0) is provided
    error InvalidGasLimit();

    /// @notice Emitted when price data is relayed to L2
    event PriceRelayed(
        uint80 indexed roundId,
        int256 indexed answer,
        uint256 timestamp,
        uint32 gasLimit
    );

    /// @notice The L1 oracle to read price data from
    AggregatorV3Interface public immutable l1Oracle;

    /// @notice The L1CrossDomainMessenger contract for Base
    IL1CrossDomainMessenger public immutable messenger;

    /// @notice The L2 oracle contract address on Base that will receive the data
    address public immutable l2Oracle;

    /// @notice Minimum gas limit for L2 execution
    uint32 public immutable minGasLimit;

    /**
     * @notice Initializes the relay contract
     * @param l1Oracle_ Address of the MaseerAggregatorLens on L1
     * @param messenger_ Address of the L1CrossDomainMessenger for Base (0x866E82a600A1414e583f7F13623F1aC5d58b0Afa on mainnet)
     * @param l2Oracle_ Address of the L2Oracle contract on Base
     * @param minGasLimit_ Minimum gas limit for L2 execution (recommended: 200000)
     */
    constructor(
        address l1Oracle_,
        address messenger_,
        address l2Oracle_,
        uint32 minGasLimit_
    ) {
        if (l1Oracle_ == address(0)) revert InvalidAddress();
        if (messenger_ == address(0)) revert InvalidAddress();
        if (l2Oracle_ == address(0)) revert InvalidAddress();
        if (minGasLimit_ == 0) revert InvalidGasLimit();

        l1Oracle = AggregatorV3Interface(l1Oracle_);
        messenger = IL1CrossDomainMessenger(messenger_);
        l2Oracle = l2Oracle_;
        minGasLimit = minGasLimit_;
    }

    /**
     * @notice Relays the latest oracle price data to L2
     * @dev Can be called by anyone. Reads from l1Oracle and sends to l2Oracle via messenger.
     *      The L2 transaction will be executed with minGasLimit gas.
     * @custom:emits PriceRelayed event with the relayed data
     */
    function relayPrice() external payable {
        // Read latest data from L1 oracle
        (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = l1Oracle.latestRoundData();

        // Encode the updatePrice call for L2
        bytes memory message = abi.encodeWithSignature(
            "updatePrice(uint80,int256,uint256,uint256,uint80)",
            roundId,
            answer,
            startedAt,
            updatedAt,
            answeredInRound
        );

        // Send message to L2 via CrossDomainMessenger
        messenger.sendMessage{value: msg.value}(l2Oracle, message, minGasLimit);

        emit PriceRelayed(roundId, answer, updatedAt, minGasLimit);
    }
}
