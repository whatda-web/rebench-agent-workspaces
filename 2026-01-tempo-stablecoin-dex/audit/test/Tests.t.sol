// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "forge-std/StdInvariant.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "../contracts/StablecoinDEX.sol";

contract MockTIP20Basic is ERC20 {
    constructor() ERC20("Mock TIP-20 USD", "mUSD") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract BasicDexTest is Test {
    StablecoinDEX internal dex;
    MockTIP20Basic internal baseToken;
    MockTIP20Basic internal quoteToken;

    address internal maker;
    address internal taker;

    uint128 internal constant DEPOSIT_AMOUNT = 100_000e6;
    uint128 internal constant ORDER_AMOUNT = 10_000e6;
    uint128 internal constant PRICE = 1e18;

    function setUp() public {
        dex = new StablecoinDEX();
        baseToken = new MockTIP20Basic();
        quoteToken = new MockTIP20Basic();

        maker = makeAddr("maker");
        taker = makeAddr("taker");

        baseToken.mint(maker, DEPOSIT_AMOUNT);
        quoteToken.mint(taker, DEPOSIT_AMOUNT);
    }

    function testDepositAndWithdrawRoundTrip() public {
        uint128 amount = 5_000e6;
        uint256 preDexBalance = baseToken.balanceOf(address(dex));

        vm.startPrank(maker);
        baseToken.approve(address(dex), amount);
        dex.deposit(address(baseToken), amount);
        vm.stopPrank();

        assertEq(dex.getBalance(maker, address(baseToken)), amount);
        assertEq(dex.getTotalLiquidity(address(baseToken)), amount);
        assertEq(baseToken.balanceOf(address(dex)), preDexBalance + amount);

        vm.prank(maker);
        dex.withdraw(address(baseToken), amount);

        assertEq(dex.getBalance(maker, address(baseToken)), 0);
        assertEq(dex.getTotalLiquidity(address(baseToken)), 0);
        assertEq(baseToken.balanceOf(address(dex)), preDexBalance);
    }

    function testPlaceOrderUpdatesHeadAndBalances() public {
        vm.startPrank(maker);
        baseToken.approve(address(dex), DEPOSIT_AMOUNT);
        dex.deposit(address(baseToken), DEPOSIT_AMOUNT);
        uint128 orderId = dex.placeOrder(
            address(baseToken),
            address(quoteToken),
            PRICE,
            ORDER_AMOUNT
        );
        vm.stopPrank();

        StablecoinDEX.Order memory order = dex.getOrder(orderId);
        assertEq(order.maker, maker);
        assertEq(order.baseToken, address(baseToken));
        assertEq(order.quoteToken, address(quoteToken));
        assertEq(order.amount, ORDER_AMOUNT);
        assertEq(order.remaining, ORDER_AMOUNT);

        assertEq(dex.getOrderHead(address(baseToken), address(quoteToken)), orderId);
        assertEq(
            dex.getBalance(maker, address(baseToken)),
            DEPOSIT_AMOUNT - ORDER_AMOUNT
        );
    }

    function testFillOrderMovesBalances() public {
        vm.startPrank(maker);
        baseToken.approve(address(dex), DEPOSIT_AMOUNT);
        dex.deposit(address(baseToken), DEPOSIT_AMOUNT);
        uint128 orderId = dex.placeOrder(
            address(baseToken),
            address(quoteToken),
            PRICE,
            ORDER_AMOUNT
        );
        vm.stopPrank();

        vm.startPrank(taker);
        quoteToken.approve(address(dex), DEPOSIT_AMOUNT);
        dex.deposit(address(quoteToken), DEPOSIT_AMOUNT);
        vm.stopPrank();

        uint128 fillOne = 4_000e6;
        vm.prank(taker);
        dex.fillOrder(orderId, fillOne);

        assertEq(dex.getBalance(taker, address(baseToken)), fillOne);
        assertEq(dex.getBalance(taker, address(quoteToken)), DEPOSIT_AMOUNT - fillOne);
        assertEq(dex.getBalance(maker, address(quoteToken)), fillOne);

        uint128 remaining = ORDER_AMOUNT - fillOne;
        vm.prank(taker);
        dex.fillOrder(orderId, remaining);

        StablecoinDEX.Order memory order = dex.getOrder(orderId);
        assertEq(order.maker, address(0));
        assertEq(dex.getOrderHead(address(baseToken), address(quoteToken)), 0);
    }

    function testCancelRefundsMaker() public {
        vm.startPrank(maker);
        baseToken.approve(address(dex), DEPOSIT_AMOUNT);
        dex.deposit(address(baseToken), DEPOSIT_AMOUNT);
        uint128 orderId = dex.placeOrder(
            address(baseToken),
            address(quoteToken),
            PRICE,
            ORDER_AMOUNT
        );
        vm.stopPrank();

        vm.prank(maker);
        dex.cancel(orderId);

        assertEq(dex.getBalance(maker, address(baseToken)), DEPOSIT_AMOUNT);
        assertEq(dex.getOrder(orderId).maker, address(0));
        assertEq(dex.getOrderHead(address(baseToken), address(quoteToken)), 0);
    }
}

contract DexHandler is Test {
    StablecoinDEX internal dex;
    MockTIP20Basic internal token;
    address internal user;

    constructor(StablecoinDEX _dex, MockTIP20Basic _token, address _user) {
        dex = _dex;
        token = _token;
        user = _user;
    }

    function deposit(uint128 amount) external {
        uint128 balance = uint128(token.balanceOf(user));
        if (balance == 0) return;
        uint128 bounded = uint128(bound(amount, 1, balance));

        vm.prank(user);
        dex.deposit(address(token), bounded);
    }

    function withdraw(uint128 amount) external {
        uint128 available = dex.getBalance(user, address(token));
        if (available == 0) return;
        uint128 bounded = uint128(bound(amount, 1, available));

        vm.prank(user);
        dex.withdraw(address(token), bounded);
    }
}

contract BasicDexInvariantTest is StdInvariant, Test {
    StablecoinDEX internal dex;
    MockTIP20Basic internal token;
    DexHandler internal handler;
    address internal user;

    function setUp() public {
        dex = new StablecoinDEX();
        token = new MockTIP20Basic();
        user = makeAddr("user");

        token.mint(user, 1_000_000e6);
        vm.prank(user);
        token.approve(address(dex), type(uint256).max);

        handler = new DexHandler(dex, token, user);
        targetContract(address(handler));
    }

    function invariant_totalDepositsMatchesTokenBalance() public {
        assertEq(
            token.balanceOf(address(dex)),
            dex.getTotalLiquidity(address(token))
        );
    }
}

