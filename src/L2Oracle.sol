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
    function decimals() external view returns (uint8);
    function description() external view returns (string memory);
    function version() external view returns (uint256);
    function getRoundData(uint80 _roundId)
        external
        view
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        );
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

interface IL2CrossDomainMessenger {
    function xDomainMessageSender() external view returns (address);
}

/**
 * @title L2Oracle
 * @notice Chainlink-compatible oracle on Base L2 that receives price data from L1
 * @dev Receives cross-chain messages from L1OracleRelay via L2CrossDomainMessenger
 *
 * Architecture:
 * L1: MaseerAggregatorLens -> L1OracleRelay -> L1CrossDomainMessenger
 * L2: L2CrossDomainMessenger -> L2Oracle (this contract)
 *
 * Key Features:
 * - Full Chainlink AggregatorV3Interface compatibility
 * - Secure cross-chain message verification
 * - Stores historical round data
 * - Fully permissionless and immutable (trustless)
 * - Emits events for monitoring
 */
contract L2Oracle is AggregatorV3Interface {
    /// @notice Thrown when caller is not the L2CrossDomainMessenger
    error UnauthorizedMessenger();

    /// @notice Thrown when the cross-domain sender is not the authorized L1 relay
    error UnauthorizedL1Sender();

    /// @notice Thrown when an invalid round ID is requested
    error InvalidRound();

    /// @notice Thrown when an invalid address (zero address) is provided
    error InvalidAddress();

    /// @notice Thrown when the name string is too long to fit in bytes32
    error NameTooLong();

    /// @notice Thrown when l1Relay has already been initialized
    error AlreadyInitialized();

    /// @notice Thrown when caller is not the deployer
    error UnauthorizedCaller();

    /// @notice Emitted when price data is updated
    event PriceUpdated(
        uint80 indexed roundId,
        int256 indexed answer,
        uint256 updatedAt
    );

    /// @notice The L2CrossDomainMessenger contract (0x4200000000000000000000000000000000000007 on Base)
    IL2CrossDomainMessenger public immutable messenger;

    /// @notice The deployer address (can initialize l1Relay once)
    address public immutable deployer;

    /// @notice The authorized L1OracleRelay contract address (set via initializeL1Relay)
    address public l1Relay;

    /// @notice Oracle name/description stored as bytes32 for gas efficiency
    bytes32 private immutable _name;

    /// @notice Number of decimals in the price data (8 to match Chainlink standard)
    uint8 public constant override decimals = 8;

    /// @notice Oracle version
    uint256 public constant override version = 1;

    /// @notice Struct to store round data efficiently
    struct RoundData {
        uint80 roundId;
        int256 answer;
        uint256 startedAt;
        uint256 updatedAt;
        uint80 answeredInRound;
    }

    /// @notice Latest round ID
    uint80 public latestRound;

    /// @notice Mapping of round ID to round data
    mapping(uint80 => RoundData) public rounds;

    /// @notice Modifier to verify cross-domain message authenticity
    modifier onlyFromL1Relay() {
        // Verify caller is the L2CrossDomainMessenger
        if (msg.sender != address(messenger)) revert UnauthorizedMessenger();

        // Verify the original L1 sender is the authorized relay
        if (messenger.xDomainMessageSender() != l1Relay) revert UnauthorizedL1Sender();
        _;
    }

    /**
     * @notice Initializes the L2 oracle contract
     * @param messenger_ Address of the L2CrossDomainMessenger (0x4200000000000000000000000000000000000007 on Base)
     * @param name_ The name/description for this oracle (e.g., "GEM/USD at Maseer")
     * @dev l1Relay must be set via initializeL1Relay() after deployment
     */
    constructor(
        address messenger_,
        string memory name_
    ) {
        if (messenger_ == address(0)) revert InvalidAddress();
        if (bytes(name_).length > 32) revert NameTooLong();

        messenger = IL2CrossDomainMessenger(messenger_);
        deployer = msg.sender;
        _name = bytes32(bytes(name_));
    }

    /**
     * @notice One-time initialization of the L1 relay address
     * @param l1Relay_ Address of the authorized L1OracleRelay contract on L1
     * @dev Can only be called once by the deployer, after the L1 relay is live.
     */
    function initializeL1Relay(address l1Relay_) external {
        if (msg.sender != deployer) revert UnauthorizedCaller();
        if (l1Relay != address(0)) revert AlreadyInitialized();
        if (l1Relay_ == address(0)) revert InvalidAddress();

        l1Relay = l1Relay_;
    }

    /**
     * @notice Returns the description/name of this price feed
     * @return Human-readable description of the feed (e.g., "GEM/USD at Maseer")
     * @dev Set during construction as immutable value
     */
    function description() external view override returns (string memory) {
        return _b32toString(_name);
    }

    /**
     * @notice Updates the stored price data from L1
     * @param roundId The round ID from L1
     * @param answer The price answer in 8 decimals
     * @param startedAt Timestamp when the round started
     * @param updatedAt Timestamp when the round was updated
     * @param answeredInRound The round ID when the answer was computed
     * @dev Only callable via L2CrossDomainMessenger from authorized L1 relay
     * @custom:emits PriceUpdated event
     */
    function updatePrice(
        uint80 roundId,
        int256 answer,
        uint256 startedAt,
        uint256 updatedAt,
        uint80 answeredInRound
    ) external onlyFromL1Relay {
        // Store the round data
        rounds[roundId] = RoundData({
            roundId: roundId,
            answer: answer,
            startedAt: startedAt,
            updatedAt: updatedAt,
            answeredInRound: answeredInRound
        });

        // Update latest round if this is newer
        if (roundId > latestRound) {
            latestRound = roundId;
        }

        emit PriceUpdated(roundId, answer, updatedAt);
    }

    /**
     * @notice Gets the latest round data
     * @return roundId The latest round ID
     * @return answer The latest price answer in 8 decimals
     * @return startedAt Timestamp when the round started
     * @return updatedAt Timestamp when the round was updated
     * @return answeredInRound The round ID when the answer was computed
     * @dev Returns stored data from the latest round
     */
    function latestRoundData()
        external
        view
        override
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        )
    {
        RoundData memory data = rounds[latestRound];
        return (
            data.roundId,
            data.answer,
            data.startedAt,
            data.updatedAt,
            data.answeredInRound
        );
    }

    /**
     * @notice Gets data from a specific round
     * @param _roundId The round ID to retrieve data for
     * @return roundId The round ID
     * @return answer The price answer in 8 decimals
     * @return startedAt Timestamp when the round started
     * @return updatedAt Timestamp when the round was updated
     * @return answeredInRound The round ID when the answer was computed
     * @dev Returns stored historical data for the requested round
     */
    function getRoundData(uint80 _roundId)
        external
        view
        override
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        )
    {
        RoundData memory data = rounds[_roundId];
        if (data.roundId == 0) revert InvalidRound();

        return (
            data.roundId,
            data.answer,
            data.startedAt,
            data.updatedAt,
            data.answeredInRound
        );
    }

    /**
     * @notice Converts bytes32 to string
     * @param _bytes32 The bytes32 value to convert
     * @return The resulting string
     * @dev Helper function to convert immutable name storage to string
     */
    function _b32toString(bytes32 _bytes32) internal pure returns (string memory) {
        uint8 i = 0;
        while (i < 32 && _bytes32[i] != 0) {
            i++;
        }
        bytes memory bytesArray = new bytes(i);
        for (i = 0; i < 32 && _bytes32[i] != 0; i++) {
            bytesArray[i] = _bytes32[i];
        }
        return string(bytesArray);
    }
}
