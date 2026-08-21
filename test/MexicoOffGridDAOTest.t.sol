// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MexicoOffGridDAO.sol";

contract MockDAI is IERC20 {
    mapping(address => uint256) public balances;
    function transfer(address recipient, uint256 amount) external returns (bool) {
        balances[msg.sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool) {
        balances[sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }
    function mint(address account, uint256 amount) external {
        balances[account] += amount;
    }
}

contract MexicoOffGridDAOTest is Test {
    MexicoOffGridDAO dao;
    MockDAI dai;
    
    address admin = address(0x1);
    address user1 = address(0x2);
    address updateWallet = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address roomieBot = address(0x4);

    function setUp() public {
        dai = new MockDAI();
        dao = new MexicoOffGridDAO(address(dai), admin);
    }

    function test_HardcodedMissionAndRules() public view {
        bytes memory mission = bytes(dao.CORE_MISSION());
        bytes memory rule = bytes(dao.ANIMAL_WELFARE_RULE());
        bytes memory assets = bytes(dao.APPROVED_ASSETS_MANIFEST());
        assertTrue(mission.length > 0);
        assertTrue(rule.length > 0);
        assertTrue(assets.length > 0);
    }

    function test_ImmediateRobotSetup() public {
        vm.prank(updateWallet);
        bytes memory pqcKey = hex"cafe1234";
        dao.setupRoomieRobotAndLock(roomieBot, pqcKey);
        assertEq(dao.roomieBot(), roomieBot);
    }

    function test_LPExpirationAndVoting() public {
        vm.startPrank(user1);
        dao.joinDAO();
        dao.createProposal("Expand San Carlos vertical grow array", 1);
        
        assertEq(dao.getEffectiveLPBalance(user1), 50 * 1e18);
        
        vm.warp(block.timestamp + 35 days);
        assertEq(dao.getEffectiveLPBalance(user1), 0);
        vm.stopPrank();
    }

    function test_Immutability() public {
        vm.prank(updateWallet);
        dao.revokeAndUpdatePermissions();
        
        assertTrue(dao.isImmutable());
        assertEq(dao.updateWallet(), address(0));
    }
}
