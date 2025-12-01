<script lang="ts">
let { onConfirm }: { onConfirm: () => void } = $props();

const steps = [
	{ icon: '✍️', text: 'Type in any text field' },
	{ icon: '👀', text: 'See grammar issues highlighted' },
	{ icon: '✨', text: 'Click to fix with AI' },
];
</script>

<main class="px-4 py-5">
  <h2 class="text-sm font-medium text-neutral-800 dark:text-neutral-100 mb-4">
    Welcome to Rulfo
  </h2>

  <ul class="space-y-3 mb-5">
    {#each steps as step, i}
      <li class="flex items-center gap-3">
        <span class="text-lg">{step.icon}</span>
        <span class="text-sm text-neutral-600 dark:text-neutral-300">{step.text}</span>
      </li>
    {/each}
  </ul>

  <button
    class="w-full py-2.5 px-4 bg-primary text-white text-sm font-medium rounded-lg hover:bg-primary-600 transition-colors"
    onclick={onConfirm}
  >
    Get started
  </button>
</main>
