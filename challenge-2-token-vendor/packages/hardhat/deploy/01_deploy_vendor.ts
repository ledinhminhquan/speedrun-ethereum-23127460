import { artifacts, deployScript } from "../rocketh/deploy.js";
import { isAddress, parseEther } from "viem";

/**
 * Deploys a contract named "Vendor" using the deployer account.
 *
 * On localhost, the deployer account is the one that comes with Hardhat, which is already funded.
 *
 * When deploying to live networks (e.g `yarn deploy --network sepolia`), the deployer account
 * should have sufficient balance to pay for the gas fees for contract creation.
 *
 * You can generate a random account with `yarn generate` which will fill DEPLOYER_PRIVATE_KEY_ENCRYPTED
 * in the .env file (used in hardhat.config.ts).
 * Run `yarn account` to check the deployer balance on every network.
 */
export default deployScript(
  async env => {
    const { deployer } = env.namedAccounts;
    const yourToken = env.get<typeof artifacts.YourToken.abi>("YourToken");

    /**
     * The address you use in the frontend (it becomes the owner of the Vendor).
     * It is read from the OWNER_ADDRESS environment variable, e.g. a line `OWNER_ADDRESS=0x...`
     * in packages/hardhat/.env. If OWNER_ADDRESS is not set, the deployer address is used.
     */
    const FRONTEND_ADDRESS = process.env.OWNER_ADDRESS?.trim() ?? "";
    if (FRONTEND_ADDRESS && !isAddress(FRONTEND_ADDRESS)) {
      throw new Error(`OWNER_ADDRESS is not a valid address: "${FRONTEND_ADDRESS}"`);
    }

    /**
     * Mode switch:
     * - If true: deploy Vendor and seed it with the token balance
     * - If false: send tokens to your frontend address (or deployer if unset)
     */
    const SEND_TOKENS_TO_VENDOR = true; // Switched on in Checkpoint 2

    const recipientAddress = FRONTEND_ADDRESS ? (FRONTEND_ADDRESS as `0x${string}`) : deployer;

    if (!SEND_TOKENS_TO_VENDOR) {
      // Send the entire initial supply to the wallet you use in the UI (useful when deployer != UI wallet).
      // If OWNER_ADDRESS is not set, this defaults to the deployer (no-op transfer).
      if (recipientAddress !== deployer) {
        await env.execute(yourToken, {
          functionName: "transfer",
          args: [recipientAddress, parseEther("1000")],
          account: deployer,
        });
      }
      return;
    } else {
      // Deploy Vendor
      const vendor = await env.deploy("Vendor", {
        account: deployer,
        artifact: artifacts.Vendor,
        args: [yourToken.address],
      });

      // Transfer tokens to Vendor (seed inventory).
      // The check makes it safe to re-run `yarn deploy`: an already seeded Vendor is not seeded again.
      const vendorTokenBalance = await env.read(yourToken, {
        functionName: "balanceOf",
        args: [vendor.address],
      });
      if (vendorTokenBalance === 0n) {
        await env.execute(yourToken, {
          functionName: "transfer",
          args: [vendor.address, parseEther("1000")],
          account: deployer,
        });
      }

      // Make the UI wallet the owner (for withdraw(), etc). Defaults to deployer if OWNER_ADDRESS is unset.
      const currentOwner = await env.read(vendor, { functionName: "owner" });
      if (currentOwner.toLowerCase() !== recipientAddress.toLowerCase()) {
        await env.execute(vendor, {
          functionName: "transferOwnership",
          args: [recipientAddress],
          account: deployer,
        });
      }

      console.log(`Vendor at ${vendor.address} is seeded with GLD and owned by ${recipientAddress}`);
    }
  },
  // Tags are useful if you have multiple deploy files and only want to run one of them.
  // e.g. yarn deploy --tags Vendor
  { tags: ["Vendor"] },
);
