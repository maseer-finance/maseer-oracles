// SPDX-License-Identifier: BUSL-1.1
// Copyright (c) 2025 Maseer LTD
//
// This file is subject to the Business Source License 1.1.
// You may not use this file except in compliance with the License.
//
// You may obtain a copy of the License at:
// https://github.com/Maseer-LTD/maseer-oracles/blob/master/LICENSE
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
}

contract MaseerPriceUSD is MaseerImplementation{

    bytes32 internal constant _NAME_SLOT       = keccak256("maseer.price.usd.name");
    bytes32 internal constant _DECIMALS_SLOT   = keccak256("maseer.price.usd.decimals");
    bytes32 internal constant _BUDS_SLOT       = keccak256("maseer.price.usd.buds");
    bytes32 internal constant _USDT_PRICE_SLOT = keccak256("maseer.price.usdt.price");
    bytes32 internal constant _USDT_PIP_SLOT   = keccak256("maseer.price.usdt.pip");

    event File(bytes32 indexed what, bytes32 data);
    event Poke(uint256 indexed price, uint256 indexed timestamp);
    event Kiss(address indexed usr);
    event Diss(address indexed usr);

    function kiss(address usr) external auth {
        _setVal(keccak256(abi.encode(_BUDS_SLOT, usr)), bytes32(uint256(1)));
        emit Kiss(usr);
    }
    function diss(address usr) external auth {
        _setVal(keccak256(abi.encode(_BUDS_SLOT, usr)), bytes32(uint256(0)));
        emit Diss(usr);
    }
    modifier buds() {
        if (uint256(_getVal(keccak256(abi.encode(_BUDS_SLOT, msg.sender)))) != 1) revert NotAuthorized(msg.sender);
        _;
    }

    constructor() {}

    function read() external view returns (uint256) {
        Pip usdtPip = Pip(_addressSlot(_USDT_PIP_SLOT));
        uint256 usdtValue = usdtPip.read();
        if (usdtValue == 0) return 0;
        uint8 _decimals = uint8(_uint256Slot(_DECIMALS_SLOT));
        uint8 usdtDecimals = usdtPip.decimals();
        // Scale Pip price up or down to Oracle decimals
        if (usdtDecimals > _decimals) {
            usdtValue = usdtValue / 10 ** (usdtDecimals - _decimals);
        } else {
            usdtValue = usdtValue * 10 ** (_decimals - usdtDecimals);
        }
        uint256 usdtPrice = _uint256Slot(_USDT_PRICE_SLOT);
        return usdtPrice * usdtValue / 10 ** _decimals;
    }

    function poke(uint256 read_) public buds {
        _poke(read_);
    }

    function pause() external auth {
        _poke(0);
    }

    function name() external view returns (string memory) {
        return _stringSlot(_NAME_SLOT);
    }

    function decimals() external view returns (uint8 decimals_) {
        return uint8(_uint256Slot(_DECIMALS_SLOT));
    }

    function paused() external view returns (bool) {
        return (_uint256Slot(_USDT_PRICE_SLOT) == 0 || Pip(_addressSlot(_USDT_PIP_SLOT)).read() == 0) ? true : false;
    }

    function file(bytes32 what, bytes32 data) external auth {
        if      (what == "price")    _poke(uint256(data));
        else if (what == "name")     _setVal(_NAME_SLOT, _b32toString(data));
        else if (what == "decimals" && uint256(data) <= 18) _setVal(_DECIMALS_SLOT, data);
        else if (what == "usdtpip")  _setVal(_USDT_PIP_SLOT, address(uint160(uint256(data))));
        else    revert UnrecognizedParam(data);
        emit    File(what, data);
    }

    function _poke(uint256 read_) internal {
        _setVal(_USDT_PRICE_SLOT, bytes32(read_));
        emit Poke(read_, block.timestamp);
    }

    function bud(address usr) external view returns (uint256) {
        return uint256(_getVal(keccak256(abi.encode(_BUDS_SLOT, usr))));
    }
}
