import {useState} from "react";
import { Link, useNavigate } from "react-router-dom";
import { SignupUser } from "../services/authService";
import "./Signup.css";

function Signup(){
    const [name, setName] = useState("");
    const [email, setEmail] = useState("");
    const [phone, setPhone] = useState("");
    const [password, setPassword] = useState("");
    const [role, setRole] = useState("buyer");
    const [error, setError] = useState("");
    const [loading, setLoading] = useState(false);
    const navigate = useNavigate();

    const handleSubmit = async (e) => {
        e.preventDefault();
        setError("");
        setLoading(true);

        try {
            await SignupUser({ name, email, phone, password, role });
            navigate("/login");
        } catch (error) {
            setError(
                error.response?.data?.detail ||
                error.response?.data?.message ||
                "Registration failed. Please check your details."
            );
        } finally {
            setLoading(false);
        }
    };

    return (
        <main className="signup-page">
            <h1>BidVerse</h1>
            <h2>Create Account</h2>
            <p>Join BidVerse and start bidding</p>
            <form onSubmit={handleSubmit}>
                <label htmlFor="signup-name">Full name</label>
                <input id="signup-name" autoComplete="name" type="text" value={name} onChange={(e) => setName(e.target.value)} required />
                <label htmlFor="signup-email">Email address</label>
                <input id="signup-email" autoComplete="email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} required />
                <label htmlFor="signup-phone">Phone number</label>
                <input id="signup-phone" autoComplete="tel" type="tel" value={phone} onChange={(e) => setPhone(e.target.value)} required />
                <label htmlFor="signup-password">Password</label>
                <input id="signup-password" autoComplete="new-password" type="password" minLength={8} aria-describedby="password-help" value={password} onChange={(e) => setPassword(e.target.value)} required />
                <small id="password-help">Use at least 8 characters (maximum 72 UTF-8 bytes).</small>
                <label htmlFor="signup-role">I want to</label>
                <select id="signup-role" value={role} onChange={(e) => setRole(e.target.value)}>
                    <option value="buyer">Buyer</option>
                    <option value="seller">Seller</option>
                </select>
                {error && <p className="form-error" role="alert">{error}</p>}
                <button type="submit" disabled={loading}>
                    {loading ? "Creating account..." : "Sign Up"}
                </button>
            </form>
            <div className="auth-links">Already have an account? <Link to="/login">Sign in →</Link></div>
        </main>
    );
}
export default Signup;
