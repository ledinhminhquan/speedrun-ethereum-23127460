import { artifacts, deployScript } from "../rocketh/deploy.js";
import { getAddress } from "viem";

export default deployScript(
  async env => {
    const { deployer } = env.namedAccounts;
    const diceGame = env.get("DiceGame");
    const diceGameAddress = diceGame.address;

    const riggedRoll = await env.deploy("RiggedRoll", {
      account: deployer,
      artifact: artifacts.RiggedRoll,
      args: [diceGameAddress],
    });

    // Only the owner can call withdraw(), so the owner should be your frontend (wallet) address.
    // Put OWNER_ADDRESS=0x... in packages/hardhat/.env (or the shell) before deploying.
    // If OWNER_ADDRESS is not set, the deployer stays the owner.
    const newOwner = getAddress(process.env.OWNER_ADDRESS || deployer);
    const currentOwner = await env.read(riggedRoll, { functionName: "owner" });

    // Skip the transaction when the owner is already correct (e.g. re-running `yarn deploy`)
    if (getAddress(currentOwner) !== newOwner) {
      await env.execute(riggedRoll, {
        functionName: "transferOwnership",
        args: [newOwner],
        account: deployer,
      });
    }

    console.log("Deployed RiggedRoll Contract Address", riggedRoll.address);
    console.log("RiggedRoll owner", await env.read(riggedRoll, { functionName: "owner" }));
  },
  { tags: ["RiggedRoll"] },
);
