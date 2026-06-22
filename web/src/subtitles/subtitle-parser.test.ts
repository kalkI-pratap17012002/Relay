import { describe, it, expect } from 'vitest'
import { parseSrt, parseVtt } from './subtitle-parser'

describe('parseSrt', () => {
  it('parses sequential SRT cues with comma-separated milliseconds', () => {
    const srt = [
      '1',
      '00:00:01,000 --> 00:00:03,500',
      'Hello there',
      '',
      '2',
      '00:00:04,200 --> 00:00:06,000',
      'Second line one',
      'Second line two',
      '',
    ].join('\n')

    const cues = parseSrt(srt)

    expect(cues).toEqual([
      { startTimeMs: 1000, endTimeMs: 3500, text: 'Hello there' },
      { startTimeMs: 4200, endTimeMs: 6000, text: 'Second line one\nSecond line two' },
    ])
  })
})

describe('parseVtt', () => {
  it('parses WebVTT cues with dot-separated milliseconds, ignoring the header', () => {
    const vtt = [
      'WEBVTT',
      '',
      '00:00:01.000 --> 00:00:03.500',
      'Hello there',
      '',
      '00:00:04.200 --> 00:00:06.000',
      'Second cue',
      '',
    ].join('\n')

    const cues = parseVtt(vtt)

    expect(cues).toEqual([
      { startTimeMs: 1000, endTimeMs: 3500, text: 'Hello there' },
      { startTimeMs: 4200, endTimeMs: 6000, text: 'Second cue' },
    ])
  })

  it('parses hour-less timestamps (mm:ss.mmm)', () => {
    const vtt = ['WEBVTT', '', '01:02.500 --> 01:05.000', 'Short form'].join('\n')

    const cues = parseVtt(vtt)

    expect(cues).toEqual([{ startTimeMs: 62_500, endTimeMs: 65_000, text: 'Short form' }])
  })
})
