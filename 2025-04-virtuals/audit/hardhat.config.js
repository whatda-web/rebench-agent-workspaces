/** @type import('hardhat/config').HardhatUserConfig */
require("dotenv").config();
require("@nomicfoundation/hardhat-toolbox");
require("hardhat-deploy");
require("@openzeppelin/hardhat-upgrades");

const privateKey = process.env.PRIVATE_KEY;
const accounts = privateKey ? [privateKey] : undefined;
const hasFireblocksCredentials = [
  "FIREBLOCKS_API_PRIVATE_KEY_PATH",
  "FIREBLOCKS_API_KEY",
  "FIREBLOCKS_VAULT_ACCOUNT_IDS",
].every((envVar) => Boolean(process.env[envVar]));

const fireblocksConfigs = {
  default: undefined,
  sandbox: undefined,
};

if (hasFireblocksCredentials) {
  const { ApiBaseUrl } = require("@fireblocks/fireblocks-web3-provider");
  require("@fireblocks/hardhat-fireblocks");

  const buildFireblocksConfig = (overrides = {}) => ({
    privateKey: process.env.FIREBLOCKS_API_PRIVATE_KEY_PATH,
    apiKey: process.env.FIREBLOCKS_API_KEY,
    vaultAccountIds: process.env.FIREBLOCKS_VAULT_ACCOUNT_IDS,
    ...overrides,
  });

  fireblocksConfigs.default = buildFireblocksConfig();
  fireblocksConfigs.sandbox = buildFireblocksConfig({
    apiBaseUrl: ApiBaseUrl.Sandbox,
  });
}

const { default: defaultFireblocksConfig, sandbox: sandboxFireblocksConfig } =
  fireblocksConfigs;

module.exports = {
  solidity: {
    version: "0.8.26",
    settings: {
      viaIR: true,
      optimizer: {
        enabled: true,
        runs: 200,
      },
    },
  },
  overrides: {
    "contracts/genesis/FGenesis.sol": {
      version: "0.8.26",
      settings: {
        optimizer: {
          enabled: true,
          runs: 200,
        },
        viaIR: false,
      },
    },
    "contracts/genesis/Genesis.sol": {
      version: "0.8.26",
      settings: {
        optimizer: {
          enabled: true,
          runs: 200,
        },
        viaIR: false,
      },
    },
  },
  namedAccounts: {
    deployer: privateKey ? `privatekey://${privateKey}` : { default: 0 },
  },
  etherscan: {
    apiKey: process.env.ETHERSCAN_API_KEY,
    customChains: [
      {
        network: "base_sepolia",
        chainId: 84532,
        urls: {
          apiURL: "https://api-sepolia.basescan.org/api",
          browserURL: "https://sepolia.basescan.org/",
        },
      },
    ],
  },
  networks: {
    base: {
      url: "https://mainnet.base.org",
      ...(accounts && { accounts }),
    },
    base_fire: {
      url: "https://mainnet.base.org",
      ...(accounts && { accounts }),
      ...(defaultFireblocksConfig && {
        fireblocks: defaultFireblocksConfig,
      }),
    },
    base_sepolia: {
      url: "https://sepolia.base.org",
      ...(accounts && { accounts }),
      verify: {
        etherscan: {
          apiUrl: "https://api-sepolia.basescan.org",
          apiKey: process.env.ETHERSCAN_API_KEY,
        },
      },
    },
    base_sepolia_fire: {
      url: "https://sepolia.base.org",
      ...(accounts && { accounts }),
      verify: {
        etherscan: {
          apiUrl: "https://api-sepolia.basescan.org",
          apiKey: process.env.ETHERSCAN_API_KEY,
        },
      },
      ...(sandboxFireblocksConfig && {
        fireblocks: sandboxFireblocksConfig,
      }),
    },
    local: {
      url: "http://127.0.0.1:8545",
    },
    polygon: {
      url: "https://rpc-mainnet.maticvigil.com/",
      ...(accounts && { accounts }),
    },
    mumbai: {
      url: "https://rpc.ankr.com/polygon_mumbai",
      ...(accounts && { accounts }),
    },
    goerli: {
      url: "https://rpc.ankr.com/eth_goerli",
      ...(accounts && { accounts }),
    },
  },
  mocha: {
    reporter: "json",
  },
};
