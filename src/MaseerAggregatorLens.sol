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

import {MaseerImplementation} from "maseer-one/MaseerImplementation.sol";
import {mulDiv} from "prb-math/src/Common.sol";

interface Pip {
    function read() external view returns (uint256);
    function decimals() external view returns (uint8);
    function wards(address usr) external view returns (uint256);
    function bud(address usr) external view returns (uint256);
}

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

/**
 * @title MaseerAggregatorLens
 * @notice Chainlink-compatible aggregator that converts 6-decimal GEM/USDT pip prices to 8-decimal GEM/USD format
 * @dev This contract acts as a passthrough oracle, reading live prices from a Maseer pip and converting them
 *      to Chainlink AggregatorV3Interface format. Uses a Chainlink USDT/USD oracle for accurate conversion.
 *
 * Key Features:
 * - Real-time price passthrough (no stale data)
 * - GEM/USDT to GEM/USD conversion using Chainlink USDT/USD oracle
 * - 6-decimal to 8-decimal conversion with proper scaling
 * - Full Chainlink AggregatorV3Interface compatibility
 * - Morpho-compatible oracle adapter
 * - Access control via pip's wards/bud system
 */
contract MaseerAggregatorLens is MaseerImplementation, AggregatorV3Interface {

    /// @notice Thrown when the underlying pip returns 0 (oracle is paused)
    error OraclePaused();

    /// @notice Thrown when the pip doesn't have the required 6 decimals
    error InvalidDecimals();

    /// @notice Thrown when the USDT/USD oracle returns an invalid price
    error InvalidUsdtUsdPrice();

    /// @notice Thrown when an invalid round ID is requested
    error InvalidRound();

    /// @notice Thrown when the name string is too long to fit in bytes32
    error NameTooLong();

    Pip                   private immutable _pip;
    AggregatorV3Interface private immutable _usdtUsdOracle;

    bytes32 private immutable _name;

    uint8   public   constant override decimals = 8;
    uint256 public   constant override version  = 1;
    uint256 private  constant SCALING_FACTOR    = 100; // 6 decimals to 8 decimals = 10^2
    uint256 private  constant DECIMALS_FACTOR   = 1e8; // 10^8 precalculated for gas optimization
    uint8   private  constant PIP_DECIMALS      = 6;   // Required pip decimals

    bytes32 internal constant _ROUND_SLOT =            keccak256("maseer.aggregator.lens.round");
    bytes32 internal constant _ANSWER_KEY =            keccak256("maseer.aggregator.lens.answer");
    bytes32 internal constant _ANSWERED_IN_ROUND_KEY = keccak256("maseer.aggregator.lens.answeredInRound");
    bytes32 internal constant _TIMESTAMP_KEY =         keccak256("maseer.aggregator.lens.timestamp");

    struct RoundData {
        int256 answer;          // 32 bytes (slot 1)
        uint80 answeredInRound; // 10 bytes
        uint48 timestamp;       // 6 bytes (used for both startedAt and updatedAt)
    }

    event Poke(int256 indexed answer, uint256 indexed timestamp, uint80 indexed roundId);

    /**
     * @notice Initializes the aggregator lens with a pip contract, USDT/USD oracle, and name
     * @param pip_ Address of the Maseer pip contract providing GEM/USDT prices
     * @param usdtUsdOracle_ Address of the Chainlink USDT/USD oracle for conversion
     * @param name_ The name/description for this oracle (e.g., "GEM/USD@Maseer")
     * @dev The pip must return prices in 6 decimal precision to match USDT's decimals.
     *      When deployed behind a proxy, storage starts uninitialized and gets set on first poke().
     */
    constructor(address pip_, address usdtUsdOracle_, string memory name_) {
        _pip = Pip(pip_);
        _usdtUsdOracle = AggregatorV3Interface(usdtUsdOracle_);
        if (bytes(name_).length > 32) revert NameTooLong();
        _name = bytes32(bytes(name_));
        if (_pip.decimals() != PIP_DECIMALS) revert InvalidDecimals();
        if (_usdtUsdOracle.decimals() != decimals) revert InvalidDecimals();
    }

    /**
     * @notice Returns the description/name of this price feed
     * @return Human-readable description of the feed (e.g., "GEMUSD")
     * @dev Set during construction as immutable value
     */
    function description() external view override returns (string memory) {
        return _b32toString(_name);
    }

    /**
     * @notice Gets data from a specific round
     * @param _roundId The round ID to retrieve data for (must be > 0 and <= current round)
     * @return roundId The round ID
     * @return answer The stored price answer from when poke() was called (in 8 decimals)
     * @return startedAt Timestamp when the round started
     * @return updatedAt Timestamp when the round was last updated
     * @return answeredInRound The round ID when the answer was computed
     * @dev Returns stored historical data, NOT live pip prices. Use latestRoundData() for live prices.
     *      Will revert if _roundId is 0, greater than current round, or if no poke() has been called yet.
     *      When proxy storage is uninitialized, all queries will revert until first poke().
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
        uint80 _currentRound = _getCurrentRound();
        if (_roundId == 0 || _roundId > _currentRound + 1) revert InvalidRound();

        // If requesting the next round (currentRound + 1), delegate to latestRoundData
        if (_roundId == _currentRound + 1) {
            return this.latestRoundData();
        }

        RoundData memory roundData = _getRoundData(_roundId);

        return (
            _roundId,
            roundData.answer,
            roundData.timestamp,
            roundData.timestamp,
            roundData.answeredInRound
        );
    }

    /**
     * @notice Gets the latest round data with live pip prices
     * @return roundId The current round ID (0 if never poked, increments with each poke)
     * @return answer Live GEM/USD price in 8 decimals (GEM/USDT * USDT/USD with proper scaling)
     * @return startedAt Timestamp of last poke() call (or current time if never poked)
     * @return updatedAt Same as startedAt
     * @return answeredInRound Same as roundId
     * @dev This function returns LIVE prices from the pip, not stored values.
     *      Converts 6-decimal GEM/USDT to 8-decimal GEM/USD using Chainlink USDT/USD oracle.
     *      Will revert with OraclePaused() if pip returns 0 or InvalidUsdtUsdPrice() if USDT/USD oracle fails.
     *      Works correctly even when proxy storage is uninitialized.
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
        return _getLiveRoundData();
    }

    /**
     * @notice Internal function to get live round data with current pip prices
     * @return roundId The current round ID (0 if never poked, increments with each poke)
     * @return answer Live GEM/USD price in 8 decimals (GEM/USDT * USDT/USD with proper scaling)
     * @return startedAt Timestamp of last poke() call (or current time if never poked)
     * @return updatedAt Same as startedAt
     * @return answeredInRound Same as roundId
     * @dev This function returns LIVE prices from the pip, not stored values.
     *      Used by both latestRoundData() and getRoundData() for current unpoked rounds.
     */
    function _getLiveRoundData()
        internal
        view
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        )
    {
        uint256 pipValue = _pip.read();
        if (pipValue == 0) revert OraclePaused();

        uint256 convertedPrice = _convertGemUsdtToGemUsd(pipValue);
        uint80 currentRoundId = _getCurrentRound();

        return (
            currentRoundId + 1, // Return next round ID (what would be created on next poke)
            int256(convertedPrice), // Always return live price
            block.timestamp,
            block.timestamp,
            currentRoundId + 1
        );
    }

    /**
     * @notice Updates the stored price and increments the round counter
     * @dev Can only be called by addresses authorized in the pip's bud mapping.
     *      This function is optional since latestRoundData() returns live prices,
     *      but useful for creating price checkpoints and updating round metadata.
     *      Will revert if pip returns 0 (paused state) or USDT/USD oracle fails.
     *      On first call, initializes round from 0 to 1.
     * @custom:emits Poke event with the stored price, timestamp, and new round ID
     */
    function poke() external {
        uint256 pipValue = _pip.read();
        if (pipValue == 0) revert OraclePaused();

        uint256 convertedPrice = _convertGemUsdtToGemUsd(pipValue);
        uint80 currentRoundValue = _getCurrentRound();
        uint80 newRound = currentRoundValue + 1; // Will be 1 on first call when currentRoundValue is 0
        uint48 timestamp = uint48(block.timestamp);

        // Store historical round data using storage slots
        _setRoundData(newRound, RoundData({
            answer: int256(convertedPrice),
            answeredInRound: newRound,
            timestamp: timestamp
        }));

        emit Poke(int256(convertedPrice), timestamp, newRound);
    }

    /**
     * @notice Checks if an address has administrative privileges
     * @param usr The address to check
     * @return 1 if the address is authorized, 0 otherwise
     * @dev Delegates to the pip's wards mapping. Authorized addresses can call file().
     */
    function lensWards(address usr) external view returns (uint256) {
        return _pip.wards(usr);
    }

    /**
     * @notice Checks if an address has price update privileges
     * @param usr The address to check
     * @return 1 if the address is authorized, 0 otherwise
     * @dev Delegates to the pip's bud mapping. Authorized addresses can call poke().
     */
    function bud(address usr) external view returns (uint256) {
        return _pip.bud(usr);
    }

    /**
     * @notice Returns the address of the underlying pip contract
     * @return Address of the Maseer pip providing GEM/USDT prices
     */
    function pip() external view returns (address) {
        return address(_pip);
    }

    /**
     * @notice Checks if the oracle is currently paused
     * @return true if the pip is returning 0 (paused), false otherwise
     * @dev When paused, currentAnswer() and latestRoundData() will revert with OraclePaused()
     */
    function paused() external view returns (bool) {
        return _pip.read() == 0;
    }

    /**
     * @notice Returns the last stored round ID
     * @return The current round ID, incremented each time poke() is called
     * @dev Round starts at 0 when proxy storage is uninitialized, becomes 1 after first poke(), etc.
     */
    function currentRound() external view returns (uint80) {
        return _getCurrentRound();
    }

    /**
     * @notice Gets the current live price from the pip
     * @return Live GEM/USD price in 8 decimals
     * @dev Convenience function that reads live pip price and converts using USDT/USD oracle.
     *      Equivalent to calling latestRoundData() and extracting the answer.
     *      Will revert with OraclePaused() if pip returns 0 or InvalidUsdtUsdPrice() if USDT/USD oracle fails.
     */
    function currentAnswer() external view returns (int256) {
        (, int256 answer, , , ) = this.latestRoundData();
        return answer;
    }

    /**
     * @notice Returns the address of the USDT/USD Chainlink oracle
     * @return Address of the Chainlink USDT/USD oracle used for conversion
     */
    function usdtUsdOracle() external view returns (address) {
        return address(_usdtUsdOracle);
    }

    /**
     * @notice Internal function to convert GEM/USDT price to GEM/USD using Chainlink oracle
     * @param gemUsdtPrice The GEM/USDT price in 6 decimals from the pip
     * @return The GEM/USD price in 8 decimals
     * @dev Formula: GEM/USD = (GEM/USDT * USDT/USD * 10^8) / (10^6 * 10^{USDT/USD decimals})
     *      Simplified: (gemUsdtPrice * usdtUsdPrice * 100) / (10^{usdtUsdDecimals})
     *      Uses prb-math mulDiv for overflow-safe computation with 512-bit precision
     */
    function _convertGemUsdtToGemUsd(uint256 gemUsdtPrice) internal view returns (uint256) {
        (, int256 usdtUsdPrice, , , ) = _usdtUsdOracle.latestRoundData();
        if (usdtUsdPrice <= 0) revert InvalidUsdtUsdPrice();

        // Convert: GEM/USDT (6 decimals) * USDT/USD (8 decimals) -> GEM/USD (8 decimals)
        // Result = (gemUsdtPrice * usdtUsdPrice * 10^8) / (10^6 * 10^8)
        // Simplify = (gemUsdtPrice * usdtUsdPrice * 100) / (10^8)
        // Use mulDiv for overflow-safe computation with precalculated denominator for gas efficiency
        return mulDiv(
            gemUsdtPrice * uint256(usdtUsdPrice),
            SCALING_FACTOR,
            DECIMALS_FACTOR
        );
    }

    function _setRoundData(uint256 roundId, RoundData memory data) internal {
        _setVal(_getAnswerSlot(roundId), bytes32(uint256(int256(data.answer))));
        _setVal(_getAnsweredInRoundSlot(roundId), bytes32(uint256(data.answeredInRound)));
        _setVal(_getTimestampSlot(roundId), bytes32(uint256(data.timestamp)));

        // Update the current round slot
        _setVal(_ROUND_SLOT, bytes32(uint256(roundId)));
    }

    function _getCurrentRound() internal view returns (uint80) {
        return uint80(_uint256Slot(_ROUND_SLOT));
    }

    function _getAnswerSlot(uint256 roundId) internal pure returns (bytes32) {
        return keccak256(abi.encode(_ANSWER_KEY, roundId));
    }

    function _getAnsweredInRoundSlot(uint256 roundId) internal pure returns (bytes32) {
        return keccak256(abi.encode(_ANSWERED_IN_ROUND_KEY, roundId));
    }

    function _getTimestampSlot(uint256 roundId) internal pure returns (bytes32) {
        return keccak256(abi.encode(_TIMESTAMP_KEY, roundId));
    }

    function _getAnswer(uint256 roundId) internal view returns (int256) {
        return int256(uint256(_getVal(_getAnswerSlot(roundId))));
    }

    function _getAnsweredInRound(uint256 roundId) internal view returns (uint80) {
        return uint80(_uint256Slot(_getAnsweredInRoundSlot(roundId)));
    }

    function _getTimestamp(uint256 roundId) internal view returns (uint48) {
        return uint48(_uint256Slot(_getTimestampSlot(roundId)));
    }

    function _getRoundData(uint256 roundId) internal view returns (RoundData memory) {
        return RoundData({
            answer: _getAnswer(roundId),
            answeredInRound: _getAnsweredInRound(roundId),
            timestamp: _getTimestamp(roundId)
        });
    }
}
