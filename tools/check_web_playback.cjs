// Run with Node after ./tools/build_release.sh web-native.
// Execute the exported Godot scripts with controlled WebGL and audio scheduling.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const web = process.argv[2] || path.resolve(__dirname, '../dist/web');
const worklet = fs.readFileSync(path.join(web, 'index.audio.worklet.js'), 'utf8');
const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
const shell = html.split('<script>').pop().split('</script>')[0];
const gl = 'WebGL2 - unavailable';

async function start(failures, delays, success, wasm = WebAssembly) {
	let downloads = 0;
	const waits = [], errors = [];
	const node = { style: {}, remove() {}, appendChild() {} };
	class Engine {
		static getMissingFeatures(needs) {
			assert.equal(needs.threads, false);
			return failures.shift() || [];
		}
		startGame() {
			downloads++;
			return Promise.resolve();
		}
	}
	await vm.runInNewContext(shell, {
		Engine, WebAssembly: wasm,
		document: { getElementById: () => node, createElement() {}, createTextNode() {} },
		console: { error(msg) { errors.push(msg); } },
		setTimeout(callback, delay) { waits.push(delay); callback(); },
	});
	assert.deepEqual(waits, delays);
	assert.equal(downloads, Number(success));
	assert.equal(errors.length, Number(!success));
	if (!success) assert.match(errors[0], /missing/);
}

function createMixer(rate, samples) {
	const pending = [];
	let processor;
	const runtime = {
		AudioWorkletProcessor: class {
			constructor() {
				this.port = { postMessage(msg) {
					assert.equal(msg.cmd, 'read');
					assert(msg.data > 0 && msg.data <= samples);
					pending.push(msg.data);
				} };
			}
		},
		sampleRate: rate,
		registerProcessor(name, Type) { processor = new Type(); },
	};
	vm.runInNewContext(worklet, runtime);
	return { processor, pending };
}

function mix(channels, quantum, silent, stall, rate, interrupt = false) {
	const samples = 4096 * channels, block = quantum * channels;
	const { processor, pending } = createMixer(rate, samples);
	const output = Array.from({ length: channels }, () => new Float32Array(quantum));
	let sent = 0, heard = 0, gaps = 0;
	function signal(size) {
		const data = new Float32Array(size);
		if (!silent) for (let i = 0; i < size; i++) data[i] = (++sent % 1000000) + 1;
		return data;
	}
	processor.parse_message('start_nothreads', [signal(samples), samples]);
	let peak = samples;
	const period = Math.floor(rate * 0.4 / quantum);
	const stalled = Math.ceil(rate * stall / 1000 / quantum);
	const total = Math.ceil(rate * 62 / quantum);
	// Interrupt the falling queue after several refills have been skipped.
	const repeat = Math.floor(rate * 16 / quantum);
	let reduced = false;
	for (let tick = 0; tick < total; tick++) {
		const before = processor.output.data_left();
		for (const channel of output) channel.fill(0);
		assert.equal(processor.process([], [output], {}), true);
		if (before < block) gaps++;
		for (let frame = 0; frame < quantum; frame++) {
			for (const channel of output) {
				const expected = before < block || silent ? 0 : (++heard % 1000000) + 1;
				if (channel[frame] !== expected) throw new Error('Audio changed or reordered');
			}
		}
		// Twenty busy frames, followed by a quiet period for latency recovery.
		const blocked = (tick < period * 20 && tick % period < stalled)
			|| (interrupt && tick >= repeat && tick < repeat + stalled);
		if (!blocked) {
			while (pending.length) processor.parse_message('chunk', signal(pending.shift()));
		}
		const lead = processor.output.data_left() + pending.reduce((a, b) => a + b, 0);
		assert(lead >= samples && lead <= samples * 2.5);
		peak = Math.max(peak, lead);
		if (interrupt && tick === repeat - 1) reduced = lead < peak && lead > samples;
	}
	if (interrupt) assert(reduced, 'Expected another stall during recovery');
	if (silent || !stall) assert.equal(peak, samples);
	if (!stall) assert.equal(gaps, 0);
	if (!silent && stall) {
		assert(peak > samples);
		const fixedGaps = 20 * Math.max(0, stalled - samples / block + 1);
		assert(gaps < fixedGaps / 3, 'Repeated stalls exhausted the reserve');
	}
	if (!silent) assert.equal(heard + processor.output.data_left(), sent);
	assert.equal(processor.output.data_left(), samples);
	processor.parse_message('stop');
	assert.equal(processor.process([], [output], {}), false);
}

// Reproduce a silent launch stall, a short burst of audible output and
// another stalled frame. Count both in-flight requests and queued samples.
function launch(rate, delay) {
	const samples = 4096 * 2;
	const { processor, pending } = createMixer(rate, samples);
	const output = [new Float32Array(128), new Float32Array(128)];
	processor.parse_message('start_nothreads', [new Float32Array(samples), samples]);
	let lead, gaps = 0;
	function tick(blocked, audible) {
		if (processor.output.data_left() < 256) gaps++;
		processor.process([], [output], {});
		if (!blocked) {
			while (pending.length) {
				const pcm = new Float32Array(pending.shift());
				if (audible) pcm.fill(0.125);
				processor.parse_message('chunk', pcm);
			}
		}
		lead = processor.output.data_left() + pending.reduce((a, b) => a + b, 0);
		assert(lead >= samples && lead <= samples * 2.5);
	}
	// Six quanta between refills model a busy but smooth 60 Hz frame.
	for (let i = 0; i < 90; i++) tick(i % 6 !== 5, true);
	assert.equal(gaps, 0);
	assert.equal(lead, samples);

	// Drain audible samples before the silent load screen.
	for (let i = 0; i < 40; i++) tick(false, false);
	for (let i = 0; i < 300; i++) tick(true, false);
	assert(gaps > 0);
	assert.equal(lead, samples);
	for (let i = 0; i < delay; i++) tick(false, false);
	for (let i = 0; i < 100; i++) tick(false, true);
	if (delay > 0) {
		assert.equal(lead, samples, 'Old gaps should not delay new audio');
		return;
	}
	assert.equal(lead, samples * 1.75);
	gaps = 0;
	// With 16 blocks still queued after these requests, the low-water
	// guard alone would not grow the buffer.
	for (let i = 0; i < 40; i++) tick(true, true);
	assert.equal(gaps, 0, 'Launch recovery did not cover the second stall');
	assert(lead > samples * 1.75, 'A full buffer of pending requests did not trigger a refill');
	tick(false, true);
	for (let i = 0; i < rate * 13 / 128; i++) tick(i % 6 !== 5, true);
	assert.equal(gaps, 0);
	assert.equal(lead, samples);
}

(async () => {
	await start([], [], true);
	await start([[gl]], [250], true);
	await start([[gl], [gl]], [250, 1000], true);
	await start([[gl], [gl], [gl]], [250, 1000], false);
	await start([[gl, 'Fetch']], [], false);
	await start([['Secure Context']], [], false);
	await start([], [], false, { validate() { return false; } });
	await start([[gl]], [250], false, { validate() { return false; } });
	let runs = 0;
	for (const rate of [44100, 48000]) {
		for (const channels of [1, 2, 6]) {
			for (const quantum of [64, 128, 256]) {
				for (const [silent, stall] of [[true, 110], [false, 0], [false, 110], [false, 180]]) {
					mix(channels, quantum, silent, stall, rate);
					runs++;
				}
			}
		}
	}
	for (const rate of [44100, 48000]) {
		for (const delay of [0, 200]) {
			launch(rate, delay);
			runs++;
		}
		mix(2, 128, false, 180, rate, true);
		runs++;
	}
	console.log('PASS 8 browser startup cases and ' + runs + ' playback cases');
})().catch(err => { console.error(err); process.exitCode = 1; });
