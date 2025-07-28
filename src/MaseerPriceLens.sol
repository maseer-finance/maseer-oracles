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

contract MaseerPriceLens is MaseerImplementation {

    Pip private immutable _pip;

    uint8   public immutable pipDecimals;
    uint8   public immutable decimals;
    uint256 public immutable pipScaling;

    bytes32 internal constant _NAME_SLOT  = keccak256("maseer.price.lens.name");
    bytes32 internal constant _PRICE_SLOT = keccak256("maseer.price.lens.price");

    event File(bytes32 indexed what, bytes32 data);
    event Poke(uint256 indexed price, uint256 indexed timestamp);

    modifier lensAuth() {
        if (_pip.wards(msg.sender) != 1) revert NotAuthorized(msg.sender);
        _;
    }
    
    modifier buds() {
        if (_pip.bud(msg.sender) != 1) revert NotAuthorized(msg.sender);
        _;
    }

    constructor(address pip_, uint8 decimals_) {
        _pip = Pip(pip_);
        decimals = decimals_;
        pipDecimals = Pip(pip_).decimals();
        pipScaling = 10 ** (27 - pipDecimals);
    }

    function read() external view returns (uint256) {
        uint256 pipValue = _pip.read();
        if (pipValue == 0) return 0;
        uint256 _price = _uint256Slot(_PRICE_SLOT);
        return _price * (pipValue * pipScaling) / 10 ** 27;
    }

    function poke(uint256 read_) public buds {
        _poke(read_);
    }

    function pause() external lensAuth {
        _poke(0);
    }

    function name() external view returns (string memory) {
        return _stringSlot(_NAME_SLOT);
    }

    function paused() external view returns (bool) {
        return (_uint256Slot(_PRICE_SLOT) == 0 || _pip.read() == 0) ? true : false;
    }

    function file(bytes32 what, bytes32 data) external lensAuth {
        if      (what == "price")    _poke(uint256(data));
        else if (what == "name")     _setVal(_NAME_SLOT, _b32toString(data));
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

    function price() external view returns (uint256) {
        return _uint256Slot(_PRICE_SLOT);
    }

    function _poke(uint256 read_) internal {
        _setVal(_PRICE_SLOT, bytes32(read_));
        emit Poke(read_, block.timestamp);
    }
}
