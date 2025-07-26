// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

/**
 * @title IMorphoChainlinkFactory
 * @notice Interface for MorphoChainlinkOracleV2Factory to test compatibility
 * @dev This interface extracts only the essential functions needed for testing
 *      without importing the full Morpho contracts that use =0.8.21
 */
interface IMorphoChainlinkFactory {
    function createMorphoChainlinkOracleV2(
        address baseVault,
        uint256 baseVaultConversionSample,
        address baseFeedOne,
        address baseFeedTwo,
        uint256 baseSemanticOracle,
        address quoteVault,
        uint256 quoteVaultConversionSample,
        address quoteFeedOne,
        address quoteFeedTwo,
        uint256 quoteSemanticOracle,
        string memory description
    ) external returns (address oracle);
}

/**
 * @title IMorphoChainlinkOracle
 * @notice Interface for the created oracle to test price retrieval
 */
interface IMorphoChainlinkOracle {
    function price() external view returns (uint256);
    function ORACLE_PRICE_SCALE() external view returns (uint256);
}