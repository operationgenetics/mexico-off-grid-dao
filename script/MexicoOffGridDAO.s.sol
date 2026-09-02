// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {MexicoOffGridDAO} from "../src/MexicoOffGridDAO.sol";

/**
 * @title MexicoOffGridDAO Deploy Script - Arbitrum One
 * @notice Deploys MexicoOffGridDAO with zero manual config beyond file path + WalletConnect signing.
 *         - OBS token (0x2D8760e2877148d239a54952A458710553B2B54b) and
 *           DESIGNATED_UPDATE_WALLET (0xaF570ce3b32D765b1236635B0f541a7487A1fB8e) are hardcoded in contract.
 *         - Arbitrum One DAI defaults to canonical 0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1 via address(0).
 *         - No env vars or constructor details needed; just sign with MetaMask/WalletConnect.
 *
 * @dev Usage (Arbitrum One):
 *      forge script script/MexicoOffGridDAO.s.sol --rpc-url $ARBITRUM_ONE_RPC --account metamask --broadcast
 *      or
 *      forge script script/MexicoOffGridDAO.s.sol --rpc-url https://arb1.arbitrum.io/rpc --interactive --broadcast
 *      Cast WalletConnect:
 *      cast wallet import metamask --interactive
 *      forge script script/MexicoOffGridDAO.s.sol --rpc-url $RPC --account metamask --broadcast -vvvv
 *
 *      For local anvil test: forge script script/MexicoOffGridDAO.s.sol --rpc-url http://127.0.0.1:8545 --private-key 0xac0974... --broadcast
 */
contract MexicoOffGridDAOScript is Script {
    function run() public {
        vm.startBroadcast();

        // Pass address(0) for both params -> contract uses canonical Arbitrum DAI and deployer as admin.
        // No extra details/entry needed. DAO vault, PQC suite, and off-grid rules are hardcoded.
        // To override for testing, set env vars ARBITRUM_DAI and ADMIN_ADDRESS, but not required for production.
        address daiArg = vm.envOr("ARBITRUM_DAI", address(0));
        address adminArg = vm.envOr("ADMIN_ADDRESS", address(0));

        MexicoOffGridDAO dao = new MexicoOffGridDAO(daiArg, adminArg);

        console.log("=== MexicoOffGridDAO Deployed (Arbitrum One) ===");
        console.log("DAO address:", address(dao));
        console.log("OBS_TOKEN_ADDRESS (vault):", dao.OBS_TOKEN_ADDRESS());
        console.log("DESIGNATED_UPDATE_WALLET:", dao.DESIGNATED_UPDATE_WALLET());
        console.log("Active updateWallet:", dao.updateWallet());
        console.log("Admin:", dao.adminAddress());
        console.log("ARBITRUM_ONE_DAI:", dao.ARBITRUM_ONE_DAI());
        console.log("ArbitrumDAI (in use):", address(dao.arbitrumDAI()));
        console.log("OBS vault token:", address(dao.obsToken()));
        console.log("THRESHOLD_DAI (5B):", dao.THRESHOLD_DAI());
        console.log("PQC suite:", dao.pqcAlgorithmSuite());
        console.log("Location:", dao.FACILITY_LOCATION());
        // Use safe try/catch for local dry-run without Arbitrum fork (DAI/OBS may not be deployed locally)
        try dao.checkFundsUnlocked() returns (bool unlocked) {
            console.log("Funds unlocked?", unlocked);
        } catch {
            console.log("Funds unlocked? -- unknown (DAI not deployed locally, check on Arbitrum One)");
        }
        try dao.getVaultObsBalance() returns (uint256 bal) {
            console.log("Vault OBS balance:", bal);
        } catch {
            console.log("Vault OBS balance: -- unknown locally");
        }
        try dao.getVaultDaiBalance() returns (uint256 daiBal) {
            console.log("Vault DAI balance:", daiBal);
        } catch {
            console.log("Vault DAI balance: -- unknown locally");
        }
        console.log("Next steps:");
        console.log(" 1. Call setupRoomieRobotAndLock(roomieAddress, pqcPublicKey) from 0xaF57... immediately (or later when hardware arrives)");
        console.log(" 2. Update PQC key via updateRoomiePqcPublicKey() when MCU received");
        console.log(" 3. After final hardware linked, call revokeAndUpdatePermissions() to make immutable");

        vm.stopBroadcast();
    }
}
