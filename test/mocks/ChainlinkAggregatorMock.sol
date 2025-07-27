// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.0;

contract ChainlinkAggregatorMock {
    int256 public answer;
    uint8 private _decimals;

    constructor(uint8 decimals_) {
        _decimals = decimals_;
    }

    function setAnswer(int256 newAnswer) external {
        answer = newAnswer;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (0, answer, 0, 0, 0);
    }

    function decimals() external view returns (uint8) {
        return _decimals;
    }
}