// Unverified: written without DevEco Studio (2026-12-18).
/**
 * [EN] Header lines in order. Names compare case-insensitively; a repeated name keeps every value. Like OkHttp's `Headers`.
 * [CN] 按顺序保存的请求头；名字不区分大小写，重复的名字保留所有值。
 */
export class CylHeaders {
  private readonly lines: string[];

  /** Flat `[name0, value0, name1, value1]`; the array is copied and not validated (use `of` or the builder). */
  constructor(namesAndValues: string[]) {
    this.lines = namesAndValues.slice();
  }

  /** Throws Error on an odd number of arguments or an invalid name or value. */
  static of(...namesAndValues: string[]): CylHeaders {
    if (namesAndValues.length % 2 !== 0) {
      throw new Error('expected name and value pairs');
    }
    const builder = new CylHeadersBuilder();
    for (let i = 0; i < namesAndValues.length; i += 2) {
      builder.add(namesAndValues[i], namesAndValues[i + 1]);
    }
    return builder.build();
  }

  /** The last value of `name`, or undefined. */
  get(name: string): string | undefined {
    const wanted = name.toLowerCase();
    for (let i = this.lines.length - 2; i >= 0; i -= 2) {
      if (this.lines[i].toLowerCase() === wanted) {
        return this.lines[i + 1];
      }
    }
    return undefined;
  }

  values(name: string): string[] {
    const wanted = name.toLowerCase();
    const found: string[] = [];
    for (let i = 0; i < this.lines.length; i += 2) {
      if (this.lines[i].toLowerCase() === wanted) {
        found.push(this.lines[i + 1]);
      }
    }
    return found;
  }

  /** Unique names (case-insensitive, first spelling kept), sorted. */
  names(): string[] {
    const seen = new Map<string, string>();
    for (let i = 0; i < this.lines.length; i += 2) {
      const key = this.lines[i].toLowerCase();
      if (!seen.has(key)) {
        seen.set(key, this.lines[i]);
      }
    }
    const keys: string[] = [];
    seen.forEach((_original: string, key: string) => {
      keys.push(key);
    });
    keys.sort();
    return keys.map((key: string): string => seen.get(key) ?? key);
  }

  get size(): number {
    return this.lines.length / 2;
  }

  name(index: number): string {
    return this.lines[index * 2];
  }

  value(index: number): string {
    return this.lines[index * 2 + 1];
  }

  forEach(action: (name: string, value: string) => void): void {
    for (let i = 0; i < this.lines.length; i += 2) {
      action(this.lines[i], this.lines[i + 1]);
    }
  }

  /** Every name with all of its values, for example to compare engines. */
  toMultimap(): Map<string, string[]> {
    const result = new Map<string, string[]>();
    this.names().forEach((name: string) => {
      result.set(name, this.values(name));
    });
    return result;
  }

  newBuilder(): CylHeadersBuilder {
    const builder = new CylHeadersBuilder();
    builder.addAllLines(this.lines);
    return builder;
  }

  toString(): string {
    const out: string[] = [];
    this.forEach((name: string, value: string) => {
      out.push(name + ': ' + value);
    });
    return out.join('\n');
  }
}

export class CylHeadersBuilder {
  private lines: string[] = [];

  /** Throws Error for a name with a space, colon or non-ASCII character, or a value with CR or LF. */
  add(name: string, value: string): CylHeadersBuilder {
    if (name.length === 0) {
      throw new Error('invalid header name: ' + name);
    }
    for (let i = 0; i < name.length; i++) {
      const c = name.charCodeAt(i);
      if (c <= 32 || c === 58 || c >= 127) {
        throw new Error('invalid header name: ' + name);
      }
    }
    if (value.indexOf('\r') >= 0 || value.indexOf('\n') >= 0) {
      throw new Error('invalid value for header ' + name);
    }
    this.lines.push(name);
    this.lines.push(value);
    return this;
  }

  set(name: string, value: string): CylHeadersBuilder {
    this.removeAll(name);
    return this.add(name, value);
  }

  removeAll(name: string): CylHeadersBuilder {
    const wanted = name.toLowerCase();
    const kept: string[] = [];
    for (let i = 0; i < this.lines.length; i += 2) {
      if (this.lines[i].toLowerCase() !== wanted) {
        kept.push(this.lines[i]);
        kept.push(this.lines[i + 1]);
      }
    }
    this.lines = kept;
    return this;
  }

  build(): CylHeaders {
    return new CylHeaders(this.lines);
  }

  /** Internal: copies lines that are already valid. */
  addAllLines(lines: string[]): void {
    for (let i = 0; i < lines.length; i++) {
      this.lines.push(lines[i]);
    }
  }
}
