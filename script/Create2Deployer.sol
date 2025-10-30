// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

/**
 * @title Create2Deployer
 * @notice Simple CREATE2 factory for deterministic deployments
 * @dev This contract allows deploying contracts to deterministic addresses
 */
contract Create2Deployer {

    event Deployed(address indexed addr, bytes32 indexed salt);

    /**
     * @notice Deploy a contract using CREATE2
     * @param salt The salt for deterministic address generation
     * @param bytecode The contract bytecode to deploy
     * @return addr The address of the deployed contract
     */
    function deploy(bytes32 salt, bytes memory bytecode) external returns (address addr) {
        assembly {
            addr := create2(0, add(bytecode, 0x20), mload(bytecode), salt)
            if iszero(extcodesize(addr)) {
                revert(0, 0)
            }
        }
        emit Deployed(addr, salt);
    }

    /**
     * @notice Compute the address of a contract deployed via CREATE2
     * @param salt The salt used for deployment
     * @param bytecode The contract bytecode
     * @param deployer The address that will deploy the contract
     * @return The predicted address
     */
    function computeAddress(
        bytes32 salt,
        bytes memory bytecode,
        address deployer
    ) external pure returns (address) {
        bytes32 bytecodeHash = keccak256(bytecode);
        bytes32 hash = keccak256(
            abi.encodePacked(bytes1(0xff), deployer, salt, bytecodeHash)
        );
        return address(uint160(uint256(hash)));
    }

    /**
     * @notice Compute the address using this contract as the deployer
     * @param salt The salt used for deployment
     * @param bytecode The contract bytecode
     * @return The predicted address
     */
    function computeAddressFromThis(
        bytes32 salt,
        bytes memory bytecode
    ) external view returns (address) {
        bytes32 bytecodeHash = keccak256(bytecode);
        bytes32 hash = keccak256(
            abi.encodePacked(bytes1(0xff), address(this), salt, bytecodeHash)
        );
        return address(uint160(uint256(hash)));
    }
}
