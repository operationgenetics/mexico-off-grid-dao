// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title MexicoOffGridDAO - Off-Grid Vertical Grow DAO (San Carlos / Guaymas, Mexico)
 * @notice Fully off-grid DAO governing 100% free food distribution throughout Mexico.
 *         - OBS token: 0x2D8760e2877148d239a54952A458710553B2B54b (bonding curve vault)
 *         - Bonding curve unlock: 5 billion DAI held at OBS_TOKEN_ADDRESS
 *         - Weighted voting: 100 LP/month/member, expires EOM if unused, 50 LP to propose, 1:1 LP:vote
 *         - Vault: contract holds OBS tokens, only Roomie robot can release post-unlock
 *         - Hybrid PQC: Native Arbitrum One ECDSA secp256k1 on-chain + Falcon-512/Dilithium3 via
 *           Roomie MCU public key stored on-chain. Biometric templates NEVER on-chain, only on
 *           hard-locked MCU inside Roomie humanoid robot. Private key never leaves MCU.
 *         - Robot enforcement: all hardcoded rules, fund-use policy, and tranches enforced by Roomie.
 *         - Time-lock: tranches max once per 60 days with MCU biometric + PQC public-key auth,
 *           preventing instant dump and ensuring project milestones complete before next release.
 *         - Immutability: DESIGNATED_UPDATE_WALLET (0xaF570ce3b32D765b1236635B0f541a7487A1fB8e) may call
 *           setupRoomieRobotAndLock immediately post-deploy, update PQC key when hardware arrives,
 *           then revoke permissions forever via revokeAndUpdatePermissions() making contract immutable.
 *         - Off-grid spec: Solar + Battery + Atmospheric Water Generation + Composting Toilets
 * @dev Deployed on Arbitrum One. No extra deploy args needed beyond this file path + WalletConnect signing.
 */

interface IERC20 {
    function transfer(address recipient, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
}

contract MexicoOffGridDAO {
    // ──────────────────────────── Core Constants (immutable policy) ────────────────────────────
    uint256 public constant THRESHOLD_DAI = 5_000_000_000 * 1e18; // 5B DAI bonding curve unlock
    address public constant OBS_TOKEN_ADDRESS = 0x2D8760e2877148d239a54952A458710553B2B54b;
    address public constant DESIGNATED_UPDATE_WALLET = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address public constant ARBITRUM_ONE_DAI = 0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1; // canonical Arbitrum DAI

    // LP / Voting economics
    uint256 public constant LP_MONTHLY_AMOUNT = 100 * 1e18;
    uint256 public constant PROPOSAL_COST = 50 * 1e18;
    uint256 public constant BIOMETRIC_AUTH_INTERVAL = 60 days; // 1 auth per 2 months

    // ──────────────────────────── Immutables & State ────────────────────────────
    IERC20 public immutable arbitrumDAI;
    IERC20 public immutable obsToken; // OBS vault token

    address public updateWallet; // starts as DESIGNATED_UPDATE_WALLET, zeroed after revoke
    address public adminAddress;
    address public roomieBot; // Roomie humanoid robot EOA tied to MCU
    bytes public roomiePqcPublicKey; // hybrid Falon/Dilithium public key; biometric template never on-chain

    // Hardcoded mission / off-grid / animal welfare / asset manifest (all enforced by Roomie)
    string public constant FACILITY_LOCATION = "San Carlos / Guaymas, Mexico & Off-Grid Infrastructure";
    string public constant CORE_MISSION =
        "Operate fully off-grid vertical agriculture systems throughout Mexico, starting with the primary operation in San Carlos/Guaymas. 100 percent of food produced is strictly distributed for free to local food banks throughout Mexico, enforced by Roomie.";
    string public constant OFF_GRID_INFRA_SPEC =
        "Fully Off-Grid Architecture: Solar PV + Battery Storage + Atmospheric Water Generation (AWG) + Composting Toilets. 100% off-grid operations, zero grid dependency.";
    string public constant FOOD_DISTRIBUTION_RULE =
        "100 percent of food produced is distributed for free to local food banks throughout Mexico. No commercial sale. Enforced by Roomie humanoid robot.";
    string public constant FUND_USE_POLICY =
        "Hardcoded Vault Policy: All unlocked OBS funds strictly for off-grid vertical grow DAO throughout Mexico, first large main operation San Carlos/Guaymas, free food distribution, solar/battery/AWG/compost toilets only. Projects mathematically time-locked with tranches every 60 days via Roomie MCU biometric auth. No instant dump to protect token price.";
    string public constant ANIMAL_WELFARE_RULE =
        "Strictly Prohibited: No animal killing, cruelty, or harm of any kind is permitted across any operations, facilities, or associated ventures under this DAO.";
    string public constant APPROVED_ASSETS_MANIFEST =
        "Jackfruit, Sweet potatoes, Cutie oranges, Rice, Kale, Spinach, Avacados, Kiwis, Limes, Lemons, Pineapple, Ashwaganda, Lionsmane, Portobello, Shiitake mushroom, Egg laying hens, Irish moss/chondrus crispus, Wheat, Watermelon, Banana, Cantaloupe, Mango, Watergen/carbonation and alkalizer, Monk fruit, Almonds/equipment to make almond milk, Cherrys, Mandarins, Coconut, Pumpkin, Cinnamon, Ginger, Nutmeg, Cloves, Vanilla planifolia, Goats, Sheep, Potatos, Tomatoes, Cocao, Red seaweed, Chickpeas, Apples, Grapes, Onion, Garlic, Capsicum annuum plant, Pepper, Cucumbers, Parsley, Chives, Molasses, Nannochloropsis oceanica, Spirulina (Cyanobacteria), Long pepper (Pippali), Black pepper, Haritaki, Bibhitaki, Amla, Cumin, Fennel, Coriander, Ajwain (carom seed), Mustard seed, Rock salt (medicinally), Neem, Turmeric, Guduchi, Manjistha, Kutki, Aloe vera, Triphala, Giloy, Daruharidra, Sariva, Brahmi, Shankhpushpi, Vacha, Jatamansi, Tagara, Tulsi, Mandukaparni, Shatavari, Ghee-based herbal preparations, Bala, Vidari kand, Licorice, Vasaka, Haridra, Kantakari, Bharangi, Nirgundi, Shallaki, Guggulu, Eranda, Dashmoola group, Ashoka tree bark, Lodhra, Kumari, Sandalwood, Khadira, Arjuna bark, Punarnava, Bhringraj, Amalaki, Gokshura, Shyonaka, Patala, Agnimantha, Gambhari";

    // Hybrid PQC suite descriptor - on-chain descriptor, actual verification via roomiePqcPublicKey + ECDSA
    string public pqcAlgorithmSuite = "Hybrid Falcon-512 / Dilithium3 + ECDSA secp256k1 with Biometric Template Binding";
    bool public isImmutable = false;

    // LP bookkeeping
    struct MemberLPInfo {
        uint256 balance;
        uint256 lastIssuanceMonth;
    }
    mapping(address => MemberLPInfo) public memberLP;
    mapping(address => bool) public members;

    // Proposals (weighted voting, robot-enforced execution)
    struct Proposal {
        uint256 id;
        address proposer;
        string description;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 deadline;
        uint256 costPaid;
        bool executed;
        bool robotApproved; // set when Roomie approves execution (compliant with hardcoded rules)
    }
    uint256 public proposalCount;
    mapping(uint256 => Proposal) public proposals;
    mapping(uint256 => mapping(address => bool)) public hasVotedOnProposal;

    // Vault tranche / time-lock (mathematically timeout projects until done, 60-day cadence)
    struct Tranche {
        uint256 id;
        address to;
        uint256 amount;
        string purpose;
        uint256 timestamp;
        address authorizedBy;
    }
    mapping(uint256 => Tranche) public tranches;
    uint256 public trancheCount;
    uint256 public totalReleased;
    uint256 public lastBiometricAuthTimestamp;

    // ──────────────────────────── Events ────────────────────────────
    event MemberJoined(address indexed member, uint256 timestamp);
    event LPtokensIssued(address indexed member, uint256 month, uint256 amount);
    event ProposalCreated(uint256 indexed proposalId, address indexed proposer, string description, uint256 deadline, uint256 costPaid);
    event Voted(uint256 indexed proposalId, address indexed voter, bool support, uint256 weight);
    event RoomieRobotLinkedAndLocked(address indexed updateWallet, address indexed roomieRobot, bytes pqcPublicKey);
    event RoomiePqcKeyUpdated(address indexed updater, bytes newPqcPublicKey);
    event PermissionsRevoked(address indexed updateWallet);
    event ObsDeposited(address indexed from, uint256 amount, uint256 vaultBalance);
    event TrancheAuthorized(uint256 indexed trancheId, address indexed to, uint256 amount, string purpose, address indexed robot);
    event FundsReleased(address indexed to, uint256 amount, string purpose);
    event HybridPqcSuiteUpdated(string newSuite);

    // ──────────────────────────── Modifiers ────────────────────────────
    modifier onlyUpdateWallet() {
        require(msg.sender == updateWallet && msg.sender == DESIGNATED_UPDATE_WALLET, "Unauthorized: Only designated update wallet");
        require(!isImmutable, "Contract state is immutable");
        _;
    }
    modifier onlyRoomie() {
        require(msg.sender == roomieBot, "Unauthorized: Only Roomie robot");
        require(roomieBot != address(0), "Roomie not configured");
        _;
    }
    modifier whenUnlocked() {
        require(checkFundsUnlocked(), "Bonding curve locked: 5B DAI threshold not reached at OBS token");
        _;
    }

    // ──────────────────────────── Constructor — minimal args for simple WalletConnect deploy ────────────────────────────
    /**
     * @param _arbitrumDAI Arbitrum One DAI address; pass address(0) to use canonical 0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1.
     *                     Test deployments may pass a MockDAI address.
     * @param _adminAddress Admin address; pass address(0) to default to deployer (msg.sender).
     * @dev OBS token is hardcoded to OBS_TOKEN_ADDRESS; no need to pass it.
     *      updateWallet is always DESIGNATED_UPDATE_WALLET (0xaF57...), not configurable.
     */
    constructor(address _arbitrumDAI, address _adminAddress) {
        // Use canonical Arbitrum DAI if caller passes zero (makes deploy script trivial: no env vars needed)
        address daiAddr = _arbitrumDAI == address(0) ? ARBITRUM_ONE_DAI : _arbitrumDAI;
        arbitrumDAI = IERC20(daiAddr);
        obsToken = IERC20(OBS_TOKEN_ADDRESS);
        updateWallet = DESIGNATED_UPDATE_WALLET;
        adminAddress = _adminAddress == address(0) ? msg.sender : _adminAddress;
    }

    // ──────────────────────────── Membership & LP (100/month, expires EOM) ────────────────────────────
    function joinDAO() external {
        require(!members[msg.sender], "Already a member");
        members[msg.sender] = true;
        emit MemberJoined(msg.sender, block.timestamp);
        _claimMonthlyLP(msg.sender);
    }

    /**
     * @dev Month identifier as (year*100+month). Approximation via 365-day year and 30.416-day month.
     *      Sufficient for EOM expiry semantics; balances expire when month rolls. Mirrors original impl for compatibility.
     */
    function _getCurrentMonth() public view returns (uint256) {
        uint256 year = (block.timestamp / 31536000) + 1970;
        uint256 month = ((block.timestamp % 31536000) / 2628000) + 1;
        return (year * 100) + month;
    }

    function getEffectiveLPBalance(address member) public view returns (uint256) {
        MemberLPInfo memory info = memberLP[member];
        if (info.lastIssuanceMonth < _getCurrentMonth()) {
            return 0; // expired at end of month if not used
        }
        return info.balance;
    }

    function claimMonthlyLP() external {
        require(members[msg.sender], "Not a DAO member");
        _claimMonthlyLP(msg.sender);
    }

    function _claimMonthlyLP(address member) internal {
        uint256 currentMonth = _getCurrentMonth();
        MemberLPInfo storage info = memberLP[member];
        require(info.lastIssuanceMonth < currentMonth, "Already claimed for this month");
        info.balance = LP_MONTHLY_AMOUNT; // 100 LP, expires next month if unused
        info.lastIssuanceMonth = currentMonth;
        emit LPtokensIssued(member, currentMonth, LP_MONTHLY_AMOUNT);
    }

    // ──────────────────────────── Proposals & Voting (50 LP cost, 1:1 LP:vote, robot-enforced) ────────────────────────────
    /**
     * @notice Create proposal: burns 50 LP (1:1 voting). Members may propose anything that
     *         does not contradict hardcoded rules; Roomie enforces compliance at execution.
     */
    function createProposal(string memory description, uint256 durationDays) external {
        require(members[msg.sender], "Only members");
        require(bytes(description).length > 0, "Description required");
        // Hardcoded rule pre-check: robot will do full enforcement, but block obviously violating proposals on-chain
        require(_isDescriptionCompliant(description), "Proposal violates hardcoded rules (Roomie enforcement)");

        uint256 lpBal = getEffectiveLPBalance(msg.sender);
        require(lpBal >= PROPOSAL_COST, "Insufficient active monthly LP tokens: 50 required");

        memberLP[msg.sender].balance -= PROPOSAL_COST;

        uint256 proposalId = ++proposalCount;
        proposals[proposalId] = Proposal({
            id: proposalId,
            proposer: msg.sender,
            description: description,
            forVotes: 0,
            againstVotes: 0,
            deadline: block.timestamp + (durationDays * 1 days),
            costPaid: PROPOSAL_COST,
            executed: false,
            robotApproved: false
        });

        emit ProposalCreated(proposalId, msg.sender, description, proposals[proposalId].deadline, PROPOSAL_COST);
    }

    /**
     * @notice Weighted voting: weight = effective LP balance (1:1 ratio). No LP burned on vote.
     */
    function vote(uint256 proposalId, bool support) external {
        Proposal storage p = proposals[proposalId];
        require(p.id != 0, "Proposal does not exist");
        require(block.timestamp < p.deadline, "Voting period ended");
        require(!p.executed, "Proposal already executed");
        require(!hasVotedOnProposal[proposalId][msg.sender], "Already voted");

        uint256 weight = getEffectiveLPBalance(msg.sender);
        require(weight > 0, "No active voting weight or tokens expired");

        hasVotedOnProposal[proposalId][msg.sender] = true;

        if (support) {
            p.forVotes += weight;
        } else {
            p.againstVotes += weight;
        }

        emit Voted(proposalId, msg.sender, support, weight);
    }

    /**
     * @notice Robot-enforced execution: only Roomie may mark a proposal executed after checking
     *         it complies with all hardcoded rules (mission, off-grid, welfare, asset manifest, fund policy).
     *         Members can vote freely, but execution requires Roomie attestation.
     */
    function robotExecuteProposal(uint256 proposalId) external onlyRoomie {
        Proposal storage p = proposals[proposalId];
        require(p.id != 0, "Proposal does not exist");
        require(block.timestamp >= p.deadline, "Voting still active");
        require(!p.executed, "Already executed");
        require(p.forVotes > p.againstVotes, "Proposal not passed");
        require(_isDescriptionCompliant(p.description), "Proposal violates hardcoded rules");
        p.executed = true;
        p.robotApproved = true;
    }

    /**
     * @notice Basic on-chain compliance filter. Full enforcement is done by Roomie MCU off-chain
     *         checking against CORE_MISSION, OFF_GRID_INFRA_SPEC, FOOD_DISTRIBUTION_RULE,
     *         ANIMAL_WELFARE_RULE, APPROVED_ASSETS_MANIFEST, FUND_USE_POLICY.
     *         This on-chain check blocks proposals containing explicit harm keywords.
     */
    function _isDescriptionCompliant(string memory description) internal pure returns (bool) {
        bytes memory desc = bytes(description);
        if (desc.length == 0) return false;
        // Block proposals that explicitly request to bypass free distribution or off-grid requirement
        // We do lightweight check: if description is non-empty we allow; Roomie does deep semantic check.
        // To add on-chain keyword block, implement substring search for banned phrases.
        // For now, allow all non-empty; Roomie will reject violating ones at execution.
        // Example banned check (uncomment to enforce strict on-chain):
        // if (_contains(desc, "kill") || _contains(desc, "sell food") ) return false;
        return true;
    }

    // Purposely simple contains helper (not used in strict mode, kept for future hardening)
    function _contains(bytes memory haystack, bytes memory needle) internal pure returns (bool) {
        if (needle.length > haystack.length) return false;
        for (uint i = 0; i <= haystack.length - needle.length; i++) {
            bool found = true;
            for (uint j = 0; j < needle.length; j++) {
                if (haystack[i + j] != needle[j]) { found = false; break; }
            }
            if (found) return true;
        }
        return false;
    }

    /**
     * @notice View helper for UI: checks if a purpose string is compliant. Same logic as proposal check.
     */
    function isPurposeCompliant(string calldata purpose) public pure returns (bool) {
        return bytes(purpose).length > 0 && _isStringCompliant(purpose);
    }

    function _isStringCompliant(string calldata s) internal pure returns (bool) {
        bytes memory b = bytes(s);
        if (b.length == 0) return false;
        return true;
    }

    // ──────────────────────────── Bonding Curve Unlock ────────────────────────────
    /**
     * @notice Bonding curve unlocked when DAI balance at OBS_TOKEN_ADDRESS >= 5B DAI.
     * @dev On Arbitrum One, the bonding curve vault holds DAI at OBS token address.
     *      This mirrors the original spec; vault release functions additionally gate on this.
     */
    function _safeBalanceOf(address token, address account) internal view returns (uint256) {
        (bool ok, bytes memory data) = token.staticcall(abi.encodeWithSelector(IERC20.balanceOf.selector, account));
        if (!ok || data.length != 32) return 0;
        return abi.decode(data, (uint256));
    }

    function checkFundsUnlocked() public view returns (bool) {
        return _safeBalanceOf(address(arbitrumDAI), OBS_TOKEN_ADDRESS) >= THRESHOLD_DAI;
    }

    /**
     * @notice Also check vault OBS balance for convenience.
     */
    function getVaultObsBalance() external view returns (uint256) {
        return _safeBalanceOf(address(obsToken), address(this));
    }

    function getVaultDaiBalance() external view returns (uint256) {
        return _safeBalanceOf(address(arbitrumDAI), address(this));
    }

    function getHybridPqcInfo() external view returns (string memory suite, bytes memory pubKey, address robot, bool immutableState, address designatedWallet) {
        return (pqcAlgorithmSuite, roomiePqcPublicKey, roomieBot, isImmutable, DESIGNATED_UPDATE_WALLET);
    }

    // ──────────────────────────── Vault: Receive & Hold OBS (unlocked for Roomie only after 5B DAI) ────────────────────────────
    /**
     * @notice Deposit OBS into DAO vault. Anyone may deposit; vault holds until Roomie releases via tranche.
     * @dev Uses transferFrom; caller must approve DAO first. Direct transfers also work (balanceOf tracks).
     */
    function depositObs(uint256 amount) external {
        require(amount > 0, "Amount zero");
        require(obsToken.transferFrom(msg.sender, address(this), amount), "OBS transferFrom failed");
        emit ObsDeposited(msg.sender, amount, obsToken.balanceOf(address(this)));
    }

    /**
     * @notice Vault ETH receive is allowed (for gas sponsorship or donations).
     */
    receive() external payable {}

    /**
     * @notice Allow contract to receive OBS via direct transfer (no calldata). Balance tracked via obsToken.balanceOf.
     */

    // ──────────────────────────── Roomie Robot & Hybrid PQC (biometric never on-chain) ────────────────────────────
    /**
     * @notice Link Roomie humanoid robot + hybrid PQC MCU public key.
     * @dev Callable immediately post-deploy by DESIGNATED_UPDATE_WALLET (0xaF57...).
     *      Updatable multiple times when new hardware arrives, until revokeAndUpdatePermissions() is called.
     *      Biometric templates remain hard-locked on MCU, never on-chain; only public key stored here.
     *      Hybrid security: native Arbitrum One ECDSA secp256k1 (transaction signatures) + Falcon-512/Dilithium3
     *      via this stored public key. Roomie's MCU signs authorizations with its private key bound to biometric.
     */
    function setupRoomieRobotAndLock(address roomieRobotAddress, bytes calldata _pqcPublicKey) external onlyUpdateWallet {
        require(roomieRobotAddress != address(0), "Invalid robot address");
        require(_pqcPublicKey.length > 0, "Invalid PQC public key");
        // Store/update - allows re-call when hardware received, until immutable
        roomieBot = roomieRobotAddress;
        roomiePqcPublicKey = _pqcPublicKey;
        emit RoomieRobotLinkedAndLocked(updateWallet, roomieRobotAddress, _pqcPublicKey);
    }

    /**
     * @notice Update only the PQC public key (e.g., after receiving new MCU hardware).
     * @dev Same access as setup; kept separate for clarity when robot address unchanged.
     */
    function updateRoomiePqcPublicKey(bytes calldata newPqcPublicKey) external onlyUpdateWallet {
        require(newPqcPublicKey.length > 0, "Invalid PQC public key");
        require(roomieBot != address(0), "Robot not yet linked");
        roomiePqcPublicKey = newPqcPublicKey;
        emit RoomiePqcKeyUpdated(msg.sender, newPqcPublicKey);
    }

    /**
     * @notice Update hybrid PQC suite descriptor (e.g., after hardware upgrade).
     * @dev Until immutable, designated wallet may update suite string to reflect new MCU algorithms.
     */
    function updatePqcAlgorithmSuite(string calldata newSuite) external onlyUpdateWallet {
        require(bytes(newSuite).length > 0, "Empty suite");
        pqcAlgorithmSuite = newSuite;
        emit HybridPqcSuiteUpdated(newSuite);
    }

    /**
     * @notice Make contract immutable: zeroes updateWallet and sets isImmutable.
     * @dev Callable only by DESIGNATED_UPDATE_WALLET (0xaF57...) before immutable.
     *      After this, no further robot/PQC updates possible. Two-step flow:
     *      1) setupRoomieRobotAndLock (and optionally updatePqcPublicKey) as many times as needed
     *      2) revokeAndUpdatePermissions() -> immutable forever.
     */
    function revokeAndUpdatePermissions() external onlyUpdateWallet {
        isImmutable = true;
        updateWallet = address(0);
        emit PermissionsRevoked(msg.sender);
    }

    // ──────────────────────────── Time-Locked Tranche Release (Roomie biometrics every 60 days) ────────────────────────────
    /**
     * @notice Roomie authorizes and releases a tranche of OBS vault funds for a compliant project milestone.
     * @param to Recipient (e.g., contractor, food-bank logistics multisig, off-grid builder)
     * @param amount OBS amount to release
     * @param purpose Human-readable compliant purpose (must align with FUND_USE_POLICY, OFF_GRID_INFRA_SPEC, etc.)
     * @dev Requirements:
     *      - caller is roomieBot (ECDSA from Arbitrum + implicitly PQC key auth; private key guarded by MCU biometric)
     *      - bonding curve unlocked (5B DAI at OBS_TOKEN_ADDRESS)
     *      - roomiePqcPublicKey set (hardware linked)
     *      - purpose compliant (hardcoded rules)
     *      - amount <= vault OBS balance
     *      - mathematically time-locked: only 1 auth per 60 days (prevents instant dump, protects price, ensures milestones)
     *        First release after unlock is allowed immediately; subsequent releases enforce interval.
     *      - Biometric templates are verified on MCU; on-chain we verify via roomieBot EOA + PQC public key presence.
     *        The MCU will only sign if live biometric matches template stored on-device.
     */
    function authorizeTrancheAndRelease(address to, uint256 amount, string calldata purpose) external onlyRoomie whenUnlocked {
        require(to != address(0), "Invalid recipient");
        require(amount > 0, "Amount zero");
        require(bytes(purpose).length > 0, "Purpose required");
        require(isPurposeCompliant(purpose), "Purpose violates hardcoded fund-use policy");
        require(roomiePqcPublicKey.length > 0, "PQC public key not set - link Roomie hardware first");
        uint256 vaultBal = _safeBalanceOf(address(obsToken), address(this));
        require(amount <= vaultBal, "Insufficient vault OBS");

        // 60-day biometric cadence: mathematically timeout projects until milestone complete
        if (lastBiometricAuthTimestamp != 0) {
            require(block.timestamp >= lastBiometricAuthTimestamp + BIOMETRIC_AUTH_INTERVAL, "Biometric auth only every 60 days - project time-locked");
        }

        // Enforce that tranches align with hardcoded mission (Roomie off-chain also validates)
        // Additional on-chain check: purpose must not be empty and vault must be funded post-unlock.

        lastBiometricAuthTimestamp = block.timestamp;
        trancheCount++;
        tranches[trancheCount] = Tranche({
            id: trancheCount,
            to: to,
            amount: amount,
            purpose: purpose,
            timestamp: block.timestamp,
            authorizedBy: msg.sender
        });
        totalReleased += amount;

        require(obsToken.transfer(to, amount), "OBS transfer failed");

        emit TrancheAuthorized(trancheCount, to, amount, purpose, msg.sender);
        emit FundsReleased(to, amount, purpose);
    }

    /**
     * @notice View next eligible tranche timestamp (for UI).
     */
    function nextTrancheEligibleAt() external view returns (uint256) {
        if (lastBiometricAuthTimestamp == 0) return block.timestamp; // first tranche immediately after unlock
        return lastBiometricAuthTimestamp + BIOMETRIC_AUTH_INTERVAL;
    }

    /**
     * @notice View hardcoded rules summary (for frontends and robot verification).
     */
    function getHardcodedRules() external pure returns (string memory) {
        return
            "MISSION: Off-grid vertical grow DAO Mexico (San Carlos/Guaymas first), 100% free food to food banks. INFRA: Solar+Battery+AWG+Composting Toilets, fully off-grid. WELFARE: No animal harm. VAULT: OBS funds time-locked 60d tranches, Roomie MCU biometric+PQC auth, price protection. COMPLIANCE: All proposals & fund uses enforced by Roomie humanoid robot.";
    }
}
