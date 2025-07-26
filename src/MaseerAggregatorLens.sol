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

contract MaseerAggregatorLens is MaseerImplementation, AggregatorV3Interface {

    error OraclePaused();

    Pip private immutable _pip;

    uint8   public constant override decimals = 8;
    uint256 public constant override version = 1;
    uint256 private constant SCALING_FACTOR = 100; // 6 decimals to 8 decimals = 10^2

    bytes32 internal constant _NAME_SLOT     = keccak256("maseer.aggregator.lens.name");
    bytes32 internal constant _ROUND_SLOT    = keccak256("maseer.aggregator.lens.round");
    bytes32 internal constant _ANSWER_SLOT   = keccak256("maseer.aggregator.lens.answer");
    bytes32 internal constant _UPDATED_SLOT  = keccak256("maseer.aggregator.lens.updated");

    event File(bytes32 indexed what, bytes32 data);
    event Poke(int256 indexed answer, uint256 indexed timestamp, uint80 indexed roundId);

    modifier lensAuth() {
        if (_pip.wards(msg.sender) != 1) revert NotAuthorized(msg.sender);
        _;
    }

    modifier buds() {
        if (_pip.bud(msg.sender) != 1) revert NotAuthorized(msg.sender);
        _;
    }

    constructor(address pip_) {
        _pip = Pip(pip_);
        require(_pip.decimals() == 6, "MaseerAggregatorLens: pip must have 6 decimals");
        _setVal(_ROUND_SLOT, bytes32(uint256(1)));
        _setVal(_UPDATED_SLOT, bytes32(block.timestamp));
    }

    function description() external view override returns (string memory) {
        return _stringSlot(_NAME_SLOT);
    }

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
        uint80 latestRound = uint80(_uint256Slot(_ROUND_SLOT));
        require(_roundId <= latestRound && _roundId > 0, "MaseerAggregatorLens: invalid round");

        return (
            _roundId,
            int256(_uint256Slot(_ANSWER_SLOT)),
            _uint256Slot(_UPDATED_SLOT),
            _uint256Slot(_UPDATED_SLOT),
            _roundId
        );
    }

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
        uint256 pipValue = _pip.read();
        if (pipValue == 0) revert OraclePaused();

        uint256 convertedPrice = pipValue * SCALING_FACTOR;

        uint80 currentRoundId = uint80(_uint256Slot(_ROUND_SLOT));
        uint256 lastUpdated = _uint256Slot(_UPDATED_SLOT);
        
        // If no update timestamp exists, use current block timestamp
        if (lastUpdated == 0) {
            lastUpdated = block.timestamp;
        }
        
        return (
            currentRoundId,
            int256(convertedPrice),
            lastUpdated,
            lastUpdated,
            currentRoundId
        );
    }

    function poke() external buds {
        uint256 pipValue = _pip.read();
        require(pipValue > 0, "MaseerAggregatorLens: invalid pip value");

        uint256 convertedPrice = pipValue * SCALING_FACTOR;
        uint80 newRound = uint80(_uint256Slot(_ROUND_SLOT)) + 1;

        _setVal(_ANSWER_SLOT, bytes32(convertedPrice));
        _setVal(_ROUND_SLOT, bytes32(uint256(newRound)));
        _setVal(_UPDATED_SLOT, bytes32(block.timestamp));

        emit Poke(int256(convertedPrice), block.timestamp, newRound);
    }

    function file(bytes32 what, bytes32 data) external lensAuth {
        if      (what == "name")     _setVal(_NAME_SLOT, _b32toString(data));
        else    revert UnrecognizedParam(data);
        emit    File(what, data);
    }

    function lensWards(address usr) external view returns (uint256) {
        return _pip.wards(usr);
    }

    function bud(address usr) external view returns (uint256) {
        return _pip.bud(usr);
    }

    function pip() external view returns (address) {
        return address(_pip);
    }

    function paused() external view returns (bool) {
        return _pip.read() == 0;
    }

    function currentRound() external view returns (uint80) {
        return uint80(_uint256Slot(_ROUND_SLOT));
    }

    function currentAnswer() external view returns (int256) {
        uint256 pipValue = _pip.read();
        if (pipValue == 0) revert OraclePaused();
        return int256(pipValue * SCALING_FACTOR);
    }
}
