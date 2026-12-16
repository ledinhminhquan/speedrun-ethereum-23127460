import { getAddress, parseEther } from "viem";
import { artifacts, deployScript } from "../rocketh/deploy.js";

/**
 * Deploys "Balloons" and "DEX", sends 10 BAL to the frontend address and seeds the DEX with liquidity.
 *
 * On localhost, the deployer account is the one that comes with Hardhat, which is already funded.
 *
 * When deploying to live networks (e.g `yarn deploy --network sepolia`), the deployer account
 * should have sufficient balance to pay for the gas fees for contract creation
 * AND for the ETH used to seed the pool (see DEX_INIT_AMOUNT below).
 *
 * You can generate a random account with `yarn generate` which will fill DEPLOYER_PRIVATE_KEY_ENCRYPTED
 * in the .env file (used in hardhat.config.ts).
 * Run `yarn account` to check the deployer balance on every network.
 *
 * Optional variables in packages/hardhat/.env:
 * - OWNER_ADDRESS: your frontend wallet address, it receives 10 BAL (default: the deployer).
 * - DEX_INIT_AMOUNT: ETH (and the same amount of BAL) used to seed the pool (default: "5", as in the README).
 */
export default deployScript(
  async ({ deploy, execute, read, namedAccounts }) => {
    const { deployer } = namedAccounts;

    const balloons = await deploy("Balloons", {
      account: deployer,
      artifact: artifacts.Balloons,
      args: [],
    });

    const dex = await deploy("DEX", {
      account: deployer,
      artifact: artifacts.DEX,
      args: [balloons.address],
    });

    // init() can only run once, so skip the setup below when this DEX already has liquidity
    // (e.g. when `yarn deploy` is run again without contract changes).
    const totalLiquidity = await read(dex, { functionName: "totalLiquidity" });
    if (totalLiquidity > 0n) {
      console.log("DEX already initialized, skipping the liquidity setup.");
      return;
    }

    // CHECKPOINT 2: send 10 balloons to the frontend address (OWNER_ADDRESS, or the deployer if it is not set).
    const frontendAddress = process.env.OWNER_ADDRESS ? getAddress(process.env.OWNER_ADDRESS) : deployer;
    console.log("Sending 10 BAL to the frontend address " + frontendAddress + "...");
    await execute(balloons, { functionName: "transfer", args: [frontendAddress, parseEther("10")], account: deployer });

    // CHECKPOINT 3: init the DEX on deploy with the same amount of ETH and BAL (starting price 1 BAL = 1 ETH).
    const initAmount = parseEther(process.env.DEX_INIT_AMOUNT || "5");
    console.log("Approving DEX (" + dex.address + ") to take Balloons from main account...");
    await execute(balloons, { functionName: "approve", args: [dex.address, initAmount], account: deployer });
    console.log("INIT exchange...");
    await execute(dex, { functionName: "init", args: [initAmount], value: initAmount, account: deployer });
  },
  // Tags are useful if you have multiple deploy files and only want to run one of them.
  // e.g. yarn deploy --tags DEX
  { tags: ["Balloons", "DEX"] },
);
