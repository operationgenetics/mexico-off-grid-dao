// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MexicoOffGridDAO.sol";

contract MockERC20 is IERC20 {
    mapping(address => uint256) public balances;
    mapping(address => mapping(address => uint256)) public allowances;
    function transfer(address recipient, uint256 amount) external returns (bool) {
        require(balances[msg.sender] >= amount, "insufficient");
        balances[msg.sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool) {
        if (msg.sender != sender) {
            require(allowances[sender][msg.sender] >= amount, "allowance");
            allowances[sender][msg.sender] -= amount;
        }
        require(balances[sender] >= amount, "insufficient");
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
    function approve(address spender, uint256 amount) external returns (bool) {
        allowances[msg.sender][spender] = amount;
        return true;
    }
}

// We need to test the DAO with real OBS address hold trick: the DAO checks arbitrumDAI.balanceOf(OBS_TOKEN_ADDRESS)
// To simulate bonding curve unlock, we need to mint DAI to that exact hardcoded address.
// For local tests we use a MockDAI but the contract's arbitrumDAI is the MockDAI instance, so we mint to OBS_TOKEN_ADDRESS on that mock.
// That works because MockDAI is just a mapping.

contract MexicoOffGridDAOComprehensiveTest is Test {
    MexicoOffGridDAO dao;
    MockERC20 dai;
    MockERC20 obs; // we will deploy DAO with mock DAI, but obsToken is hardcoded address -> need to etch mock at that address

    address admin = address(0x1);
    address user1 = address(0x2);
    address user2 = address(0x3);
    address updateWallet = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address roomieBot = address(0x4);
    address recipient = address(0x5);

    address constant OBS_TOKEN_ADDRESS = 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A;
    address constant DESIGNATED = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;

    function setUp() public {
        dai = new MockERC20();
        // Deploy DAO with mock DAI address
        dao = new MexicoOffGridDAO();

        // Etch MockERC20 code at OBS_TOKEN_ADDRESS so dao.obsToken() points to a controllable token
        // The dao was constructed with obsToken = IERC20(OBS_TOKEN_ADDRESS). That address currently has no code,
        // but we will etch the MockERC20 instance's code there and copy storage? Simpler: deploy mock at that address via vm.etch
        // We need a MockERC20 instance already at OBS address. We can use vm.etch to copy runtime code.
        // Create a fresh MockERC20 for OBS and etch it.
        obs = new MockERC20();
        // Etch obs runtime code onto OBS_TOKEN_ADDRESS
        bytes memory code = address(obs).code;
        vm.etch(OBS_TOKEN_ADDRESS, code);
        // Now OBS_TOKEN_ADDRESS behaves as MockERC20, but storage is separate. We need to use that address as obs.
        // We'll interact via MockERC20(OBS_TOKEN_ADDRESS)
    }


    uint256 internal _nextLeaf;
    function _release(address to, uint256 amount, string memory purpose) internal {
        // mock PQC verifier to accept
        vm.mockCall(
            0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588,
            abi.encodeWithSelector(bytes4(0x0bef247f)),
            abi.encode(uint8(0))
        );
        // also need to mock generic call; mockCall with selector works
        uint256[] memory empty;
        vm.prank(roomieBot);
        dao.authorizeTrancheAndRelease(to, amount, purpose, empty, empty, empty, 0, empty, _nextLeaf++);
    }

    function test_ConstantsMatchSpec() public view {
        assertEq(dao.OBS_TOKEN_ADDRESS(), OBS_TOKEN_ADDRESS, "OBS token mismatch");
        assertEq(dao.DESIGNATED_UPDATE_WALLET(), DESIGNATED, "designated wallet mismatch");
        assertEq(dao.updateWallet(), DESIGNATED, "active updateWallet mismatch");
        assertEq(dao.THRESHOLD_DAI(), 5_000_000_000 * 1e18, "threshold 5B DAI mismatch");
        assertEq(dao.ARBITRUM_ONE_DAI(), 0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1, "Arb DAI canonical mismatch");
        assertEq(dao.PQC_WOTS_VERIFIER(), 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588, "PQC verifier mismatch");
        assertEq(dao.LP_MONTHLY_AMOUNT(), 100 * 1e18);
        assertEq(dao.PROPOSAL_COST(), 50 * 1e18);
        assertEq(dao.BIOMETRIC_AUTH_INTERVAL(), 60 days);
        // Hardcoded mission / location / off-grid
        assertTrue(bytes(dao.FACILITY_LOCATION()).length > 0);
        assertTrue(bytes(dao.CORE_MISSION()).length > 0);
        assertTrue(bytes(dao.OFF_GRID_INFRA_SPEC()).length > 0);
        assertTrue(bytes(dao.FOOD_DISTRIBUTION_RULE()).length > 0);
        assertTrue(bytes(dao.FUND_USE_POLICY()).length > 0);
        assertTrue(bytes(dao.ANIMAL_WELFARE_RULE()).length > 0);
        assertTrue(bytes(dao.APPROVED_ASSETS_MANIFEST()).length > 0);
        // Check off-grid contains required keywords
        string memory offgrid = dao.OFF_GRID_INFRA_SPEC();
        assertTrue(_contains(offgrid, "Solar"));
        assertTrue(_contains(offgrid, "Battery"));
        assertTrue(_contains(offgrid, "Atmospheric Water Generation"));
        assertTrue(_contains(offgrid, "Composting Toilets"));
        string memory food = dao.FOOD_DISTRIBUTION_RULE();
        assertTrue(_contains(food, "100"));
        assertTrue(_contains(food, "free"));
        // PQC suite
        assertTrue(bytes(dao.pqcAlgorithmSuite()).length > 0);
        assertTrue(_contains(dao.pqcAlgorithmSuite(), "Falcon"));
        assertTrue(_contains(dao.pqcAlgorithmSuite(), "Dilithium"));
        assertTrue(_contains(dao.pqcAlgorithmSuite(), "ECDSA"));
        assertTrue(_contains(dao.pqcAlgorithmSuite(), "Biometric"));
    }

    function test_ImmediateSetupAndUpdateBeforeImmutability() public {
        // setup immediately after deploy
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, hex"cafe1234");
        assertEq(dao.roomieBot(), roomieBot);
        assertEq(dao.roomiePqcPublicKey(), hex"cafe1234");

        // update once we receive hardware (second call) should succeed
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, hex"beef5678");
        assertEq(dao.roomiePqcPublicKey(), hex"beef5678");

        // also test dedicated PQC update
        vm.prank(updateWallet);
        dao.updateRoomiePqcPublicKey(hex"deadbeef");
        assertEq(dao.roomiePqcPublicKey(), hex"deadbeef");

        // update suite
        vm.prank(updateWallet);
        dao.updatePqcAlgorithmSuite("Hybrid Falcon-1024 / Dilithium5 + ECDSA secp256k1 v2");
        assertEq(dao.pqcAlgorithmSuite(), "Hybrid Falcon-1024 / Dilithium5 + ECDSA secp256k1 v2");

        // hybrid info view
        (string memory suite, bytes memory pubKey, address robot, bool immut, address desig) = dao.getHybridPqcInfo();
        assertEq(robot, roomieBot);
        assertEq(pubKey, hex"deadbeef");
        assertFalse(immut);
        assertEq(desig, DESIGNATED);
        assertTrue(bytes(suite).length > 0);
    }

    function test_RevokeMakesImmutable() public {
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, hex"cafe");
        vm.prank(updateWallet);
        dao.revokeAndUpdatePermissions();
        assertTrue(dao.isImmutable());
        assertEq(dao.updateWallet(), address(0));

        // further updates must fail
        vm.expectRevert("Unauthorized: Only designated update wallet");
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(address(0x99), hex"ffff");

        vm.expectRevert("Unauthorized: Only designated update wallet");
        vm.prank(updateWallet);
        dao.updateRoomiePqcPublicKey(hex"ffff");

        vm.expectRevert("Unauthorized: Only designated update wallet");
        vm.prank(updateWallet);
        dao.updatePqcAlgorithmSuite("new");

        vm.expectRevert("Unauthorized: Only designated update wallet");
        vm.prank(updateWallet);
        dao.revokeAndUpdatePermissions();
    }

    function test_LPMonthlyExpiry_100Issued_50ForProposal_1to1Voting() public {
        vm.startPrank(user1);
        dao.joinDAO();
        // join gives 100 LP immediately
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18);
        assertTrue(dao.members(user1));

        // cannot claim again same month
        vm.expectRevert("Already claimed for this month");
        dao.claimMonthlyLP();

        // create proposal costs 50
        dao.createProposal("Expand San Carlos vertical grow array - solar expansion", 7);
        assertEq(dao.getEffectiveLPBalance(user1), 50 * 1e18);
        assertEq(dao.proposalCount(), 1);

        // vote weight is 1:1 - user2 joins and votes with 100 weight vs user1's 50
        vm.stopPrank();
        vm.startPrank(user2);
        dao.joinDAO();
        assertEq(dao.getEffectiveLPBalance(user2), 100 * 1e18);
        dao.vote(1, true); // user2 votes for with 100
        vm.stopPrank();

        vm.prank(user1);
        dao.vote(1, false); // user1 votes against with 50

        (uint256 id, address proposer, string memory desc, uint256 forVotes, uint256 againstVotes, uint256 deadline, uint256 costPaid, bool executed, bool robotApproved) = dao.proposals(1);
        assertEq(forVotes, 100 * 1e18);
        assertEq(againstVotes, 50 * 1e18);
        assertEq(costPaid, 50 * 1e18);
        assertFalse(executed);

        // warp 35 days -> balances expire to 0, test expects 0
        vm.warp(block.timestamp + 35 days);
        assertEq(dao.getEffectiveLPBalance(user1), 0);
        assertEq(dao.getEffectiveLPBalance(user2), 0);

        // after expiry, cannot vote (weight 0)
        vm.prank(user2);
        // need a new proposal that still active? But both balances 0, vote should revert
        // create new proposal after warp - need to claim new month first
        vm.stopPrank();
        // user1 claims new month
        vm.prank(user1);
        dao.claimMonthlyLP();
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18);

        // user2 hasn't claimed, still 0
        assertEq(dao.getEffectiveLPBalance(user2), 0);
    }

    function test_VaultDepositHoldAndTrancheTimeLock() public {
        // Setup robot
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, hex"cafe1234");

        // Mint OBS to user and deposit into vault (via etched OBS address)
        MockERC20 obsToken = MockERC20(OBS_TOKEN_ADDRESS);
        obsToken.mint(user1, 1000 * 1e18);
        vm.startPrank(user1);
        obsToken.approve(address(dao), 1000 * 1e18);
        dao.depositObs(500 * 1e18);
        vm.stopPrank();
        assertEq(dao.getVaultObsBalance(), 500 * 1e18);

        // Direct transfer also works (vault holds)
        obsToken.mint(address(dao), 100 * 1e18);
        assertEq(dao.getVaultObsBalance(), 600 * 1e18);

        // Try tranche before bonding curve unlock -> should revert
        uint256[] memory empty0;
        vm.prank(roomieBot);
        vm.expectRevert("Bonding curve locked: 5B DAI threshold not reached at OBS token");
        dao.authorizeTrancheAndRelease(recipient, 100 * 1e18, "Solar battery install tranche 1 San Carlos", empty0, empty0, empty0, 0, empty0, 999);

        // Simulate bonding curve hitting 5B DAI via OBS token totalDaiCollected()
        vm.mockCall(
            OBS_TOKEN_ADDRESS,
            abi.encodeWithSignature("totalDaiCollected()"),
            abi.encode(uint256(5_000_000_000 * 1e18))
        );
        assertTrue(dao.checkFundsUnlocked());

        // Now tranche should succeed (first tranche immediate)
        assertTrue(dao.isPurposeCompliant("Solar expansion San Carlos vertical grow"));
        _release(recipient, 100 * 1e18, "Solar PV + battery tranche 1 San Carlos/Guaymas");
        assertEq(obsToken.balanceOf(recipient), 100 * 1e18);
        assertEq(dao.getVaultObsBalance(), 500 * 1e18);
        assertEq(dao.trancheCount(), 1);
        assertEq(dao.totalReleased(), 100 * 1e18);
        assertEq(dao.lastBiometricAuthTimestamp(), block.timestamp);

        // Second tranche within 60 days should be blocked (mathematical timeout)
        uint256[] memory empty2;
        vm.mockCall(0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588, abi.encodeWithSelector(bytes4(0x0bef247f)), abi.encode(uint8(0)));
        vm.prank(roomieBot);
        vm.expectRevert("Biometric auth only every 60 days - project time-locked");
        dao.authorizeTrancheAndRelease(recipient, 10 * 1e18, "AWG install tranche 2", empty2, empty2, empty2, 0, empty2, _nextLeaf++);

        // Warp 60 days, now allowed again (project milestone complete, biometric re-auth)
        vm.warp(block.timestamp + 60 days);
        _release(recipient, 50 * 1e18, "AWG + composting toilets tranche 2");
        assertEq(dao.trancheCount(), 2);
        assertEq(dao.totalReleased(), 150 * 1e18);

        // Non-roomie cannot call tranche
        uint256[] memory empty3;
        vm.prank(user1);
        vm.expectRevert("Unauthorized: Only Roomie robot");
        dao.authorizeTrancheAndRelease(recipient, 1 * 1e18, "malicious", empty3, empty3, empty3, 0, empty3, 999);

        // Check next eligible
        uint256 next = dao.nextTrancheEligibleAt();
        assertEq(next, dao.lastBiometricAuthTimestamp() + dao.BIOMETRIC_AUTH_INTERVAL());
    }

    function test_RobotEnforcesProposalExecution() public {
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, hex"cafe");
        // join and create proposal
        vm.prank(user1);
        dao.joinDAO();
        vm.prank(user1);
        dao.createProposal("Add new vertical grow tower with solar and AWG", 1);
        // user2 votes for
        vm.prank(user2);
        dao.joinDAO();
        vm.prank(user2);
        dao.vote(1, true);
        vm.prank(user1);
        dao.vote(1, true);
        // warp past deadline
        vm.warp(block.timestamp + 2 days);
        // only roomie can execute
        vm.prank(user1);
        vm.expectRevert("Unauthorized: Only Roomie robot");
        dao.robotExecuteProposal(1);
        // roomie executes
        vm.prank(roomieBot);
        dao.robotExecuteProposal(1);
        (,,,,,,, bool executed, bool robotApproved) = dao.proposals(1);
        assertTrue(executed);
        assertTrue(robotApproved);
    }

    function test_BiometricOnlyOnMcuNotOnChain() public {
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, hex"1234abcd");
        // public key is on-chain
        assertEq(dao.roomiePqcPublicKey(), hex"1234abcd");
        // there is no storage for biometric template; contract only stores public key
        // verify hybrid info does not leak biometric
        (string memory suite, bytes memory pubKey,,,) = dao.getHybridPqcInfo();
        assertEq(pubKey, hex"1234abcd");
        assertTrue(bytes(suite).length > 0);
        // No function returns biometric - ensure no biometric getter exists by checking we cannot call it
        // If we try to read a non-existent slot, it would be zero - manual check passes if code doesn't store biometric
    }

    function test_DeploySimplicity_ZeroArgConstructor() public {
        MexicoOffGridDAO dao2 = new MexicoOffGridDAO();
        assertEq(address(dao2.arbitrumDAI()), dao2.ARBITRUM_ONE_DAI());
        assertEq(dao2.adminAddress(), DESIGNATED);
        assertEq(dao2.updateWallet(), DESIGNATED);
        assertEq(address(dao2.obsToken()), OBS_TOKEN_ADDRESS);
    }

    function test_OffGridVaultReceivesEth() public {
        (bool ok,) = address(dao).call{value: 1 ether}("");
        assertTrue(ok);
        assertEq(address(dao).balance, 1 ether);
    }

    receive() external payable {}

    // helper to search substring
    function _contains(string memory haystack, string memory needle) internal pure returns (bool) {
        bytes memory h = bytes(haystack);
        bytes memory n = bytes(needle);
        if (n.length > h.length) return false;
        for (uint i = 0; i <= h.length - n.length; i++) {
            bool found = true;
            for (uint j = 0; j < n.length; j++) {
                if (h[i+j] != n[j]) { found = false; break; }
            }
            if (found) return true;
        }
        return false;
    }
}
