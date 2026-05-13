// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface Vm {
    function startBroadcast() external;
    function stopBroadcast() external;
    function envOr(string calldata key, address defaultValue) external returns (address);
    function projectRoot() external view returns (string memory);
    function serializeAddress(string calldata obj, string calldata key, address value) external returns (string memory);
    function writeJson(string calldata json, string calldata path) external;
}

Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

import {SecondSwap_WhitelistDeployer} from "../contracts/SecondSwap_WhitelistDeployer.sol";
import {SecondSwap_VestingDeployer} from "../contracts/SecondSwap_VestingDeployer.sol";
import {SecondSwap_VestingManager} from "../contracts/SecondSwap_VestingManager.sol";
import {SecondSwap_MarketplaceSetting} from "../contracts/SecondSwap_MarketplaceSetting.sol";
import {SecondSwap_Marketplace} from "../contracts/SecondSwap_Marketplace.sol";
import {TestToken1} from "../contracts/USDT.sol";

import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";
import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

contract DeploySecondSwap {
    struct Config {
        address admin;
        address feeCollector;
        address usdt;
        address initialPaymentToken;
    }

    struct Deployment {
        SecondSwap_WhitelistDeployer whitelistDeployer;
        ProxyAdmin proxyAdmin;
        SecondSwap_VestingDeployer vestingDeployerImpl;
        SecondSwap_VestingDeployer vestingDeployer;
        SecondSwap_VestingManager vestingManagerImpl;
        SecondSwap_VestingManager vestingManager;
        SecondSwap_MarketplaceSetting marketplaceSetting;
        SecondSwap_Marketplace marketplaceImpl;
        SecondSwap_Marketplace marketplace;
    }

    function run() external {
        Config memory cfg = _loadConfig();

        vm.startBroadcast();
        address broadcaster = tx.origin;

        if (cfg.admin == address(0)) {
            cfg.admin = broadcaster;
        }
        if (cfg.feeCollector == address(0)) {
            cfg.feeCollector = cfg.admin;
        }

        require(cfg.admin == broadcaster, "broadcast signer must match admin");

        TestToken1 localUsdt;
        if (cfg.usdt == address(0)) {
            localUsdt = new TestToken1();
            cfg.usdt = address(localUsdt);
        }
        if (cfg.initialPaymentToken == address(0)) {
            cfg.initialPaymentToken = cfg.usdt;
        }

        Deployment memory deployed;

        deployed.whitelistDeployer = new SecondSwap_WhitelistDeployer();

        deployed.proxyAdmin = new ProxyAdmin(cfg.admin);

        deployed.vestingDeployerImpl = new SecondSwap_VestingDeployer();

        bytes memory vestingDeployerInit = abi.encodeCall(
            SecondSwap_VestingDeployer.initialize,
            (cfg.admin, address(0))
        );
        deployed.vestingDeployer = SecondSwap_VestingDeployer(
            address(
                new TransparentUpgradeableProxy(
                    address(deployed.vestingDeployerImpl),
                    address(deployed.proxyAdmin),
                    vestingDeployerInit
                )
            )
        );

        deployed.vestingManagerImpl = new SecondSwap_VestingManager();
        bytes memory vestingManagerInit = abi.encodeCall(SecondSwap_VestingManager.initialize, (cfg.admin));
        deployed.vestingManager = SecondSwap_VestingManager(
            address(
                new TransparentUpgradeableProxy(
                    address(deployed.vestingManagerImpl),
                    address(deployed.proxyAdmin),
                    vestingManagerInit
                )
            )
        );

        deployed.marketplaceSetting = new SecondSwap_MarketplaceSetting(
            cfg.feeCollector,
            cfg.admin,
            address(deployed.whitelistDeployer),
            address(deployed.vestingManager),
            cfg.usdt
        );

        deployed.marketplaceImpl = new SecondSwap_Marketplace();
        bytes memory marketplaceInit = abi.encodeCall(
            SecondSwap_Marketplace.initialize,
            (cfg.initialPaymentToken, address(deployed.marketplaceSetting))
        );
        deployed.marketplace = SecondSwap_Marketplace(
            address(
                new TransparentUpgradeableProxy(
                    address(deployed.marketplaceImpl),
                    address(deployed.proxyAdmin),
                    marketplaceInit
                )
            )
        );

        // Wire dependencies - requires admin signer (enforced above)
        deployed.vestingManager.setVestingDeployer(address(deployed.vestingDeployer));
        deployed.vestingDeployer.setManager(address(deployed.vestingManager));
        deployed.vestingManager.setMarketplace(address(deployed.marketplace));

        vm.stopBroadcast();

        _writeDeployment(cfg, deployed);
    }

    function _loadConfig() internal returns (Config memory cfg) {
        cfg.admin = vm.envOr("SECOND_SWAP_ADMIN", address(0));
        cfg.feeCollector = vm.envOr("SECOND_SWAP_FEE_COLLECTOR", address(0));
        cfg.usdt = vm.envOr("SECOND_SWAP_USDT", address(0));
        cfg.initialPaymentToken = vm.envOr("SECOND_SWAP_INITIAL_PAYMENT_TOKEN", address(0));
    }

    function _writeDeployment(Config memory cfg, Deployment memory deployed) internal {
        string memory label = "deployment";
        string memory json = vm.serializeAddress(label, "Admin", cfg.admin);
        json = vm.serializeAddress(label, "FeeCollector", cfg.feeCollector);
        json = vm.serializeAddress(label, "USDT", cfg.usdt);
        json = vm.serializeAddress(label, "InitialPaymentToken", cfg.initialPaymentToken);
        json = vm.serializeAddress(label, "WhitelistDeployer", address(deployed.whitelistDeployer));
        json = vm.serializeAddress(label, "ProxyAdmin", address(deployed.proxyAdmin));
        json = vm.serializeAddress(label, "VestingDeployerImpl", address(deployed.vestingDeployerImpl));
        json = vm.serializeAddress(label, "VestingDeployerProxy", address(deployed.vestingDeployer));
        json = vm.serializeAddress(label, "VestingManagerImpl", address(deployed.vestingManagerImpl));
        json = vm.serializeAddress(label, "VestingManagerProxy", address(deployed.vestingManager));
        json = vm.serializeAddress(label, "MarketplaceSetting", address(deployed.marketplaceSetting));
        json = vm.serializeAddress(label, "MarketplaceImpl", address(deployed.marketplaceImpl));
        json = vm.serializeAddress(label, "MarketplaceProxy", address(deployed.marketplace));

        string memory path = string.concat(vm.projectRoot(), "/deploy-latest.json");
        vm.writeJson(json, path);
    }
}
