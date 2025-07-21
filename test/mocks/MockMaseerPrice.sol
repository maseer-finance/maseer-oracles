// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

contract MockMaseerPrice {

    uint256 internal _price;
    uint8   internal _decimals;

    function setPrice(uint256 price_) external {
        _price = price_;
    }

    function setDecimals(uint8 decimals_) external {
        _decimals = decimals_;
    }

    function decimals() external view returns ( uint8 ) {
        return _decimals;
    }

    function read() external view returns (uint256) {
        return _price;
    }

    function paused() external view returns (bool) {
        return _price == 0;
    }
}
