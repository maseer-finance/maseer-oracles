// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title IMorphoChainlinkOracle
 * @notice Interface for the created oracle to test price retrieval
 */
interface IMorphoChainlinkOracle {
    function price() external view returns (uint256);
    function ORACLE_PRICE_SCALE() external view returns (uint256);
}